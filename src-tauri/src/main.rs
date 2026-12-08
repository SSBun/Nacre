#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

#[cfg(target_os = "macos")]
mod native_picker;

use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use std::{
    fs::{self, File},
    io::Read,
    path::{Path, PathBuf},
    sync::Mutex,
};
use tauri::{Emitter, Manager};
use tauri::menu::{Menu, MenuItem, Submenu};
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_opener::OpenerExt;

const MAX_FILE_BYTES: u64 = 32 * 1024 * 1024;
const MAX_DEPTH: usize = 32;

#[derive(Default, Deserialize, Serialize)]
struct Grants {
    files: Vec<PathBuf>,
    directories: Vec<PathBuf>,
}

struct Access {
    grants: Mutex<Grants>,
    store: PathBuf,
}

impl Access {
    fn authorize(&self, path: &Path) -> Result<PathBuf, String> {
        let canonical = path.canonicalize().map_err(|_| "文件不存在或不可访问")?;
        let grants = self.grants.lock().map_err(|_| "授权状态不可用")?;
        // Canonicalize the request, not the stored root: a replaced symlink cannot redirect a grant.
        if grants.files.contains(&canonical)
            || grants
                .directories
                .iter()
                .any(|root| canonical.starts_with(root))
        {
            Ok(canonical)
        } else {
            Err("此路径未授权，请通过“导入”重新选择文件或目录".into())
        }
    }

    fn grant(&self, path: &Path, directory: bool) -> Result<String, String> {
        let canonical = path.canonicalize().map_err(|_| "无法访问所选路径")?;
        if directory != canonical.is_dir() {
            return Err("所选路径类型不匹配".into());
        }
        let mut grants = self.grants.lock().map_err(|_| "授权状态不可用")?;
        let paths = if directory {
            &mut grants.directories
        } else {
            &mut grants.files
        };
        let added = !paths.contains(&canonical);
        if added {
            paths.push(canonical.clone());
        }
        let persist = (|| {
            let temporary = self.store.with_extension("tmp");
            let bytes = serde_json::to_vec(&*grants).map_err(|_| "无法编码授权记录")?;
            fs::write(&temporary, bytes).map_err(|_| "无法保存授权记录")?;
            fs::rename(temporary, &self.store).map_err(|_| "无法更新授权记录")
        })();
        if let Err(error) = persist {
            if added {
                let paths = if directory {
                    &mut grants.directories
                } else {
                    &mut grants.files
                };
                paths.retain(|item| item != &canonical);
            }
            return Err(error.into());
        }
        Ok(display_path(&canonical))
    }
}

#[derive(Default)]
struct PendingOpen(Mutex<Option<tauri::Url>>);

#[tauri::command]
async fn take_opened_file(app: tauri::AppHandle) -> Result<Option<SelectedEntry>, String> {
    // The frontend can call this only after setup has initialized Access.
    tauri::async_runtime::spawn_blocking(move || {
        let url = app.state::<PendingOpen>().0.lock().map_err(|_| "文件打开状态不可用")?.take();
        url.map(|url| {
            let path = url.to_file_path().map_err(|_| "仅支持打开本地文件或目录")?;
            let canonical = path.canonicalize().map_err(|_| "文件不存在或不可访问")?;
            let directory = canonical.is_dir();
            if !directory && (!canonical.is_file() || file_kind(&canonical) == "other") {
                return Err("请选择 Markdown、JSON、HTML、PDF、图片文件或目录".into());
            }
            // Grant only the system-selected entry; a file never grants its parent directory.
            let path = app.state::<Access>().grant(&canonical, directory)?;
            Ok(SelectedEntry {
                kind: if directory { "directory" } else { "file" },
                path,
            })
        }).transpose()
    }).await.map_err(|_| "系统文件打开任务失败")?
}

#[cfg(target_os = "macos")]
fn receive_opened_file(app: &tauri::AppHandle, url: tauri::Url) {
    // macOS can deliver Opened before setup, so do not access grants here.
    if let Ok(mut pending) = app.state::<PendingOpen>().0.lock() {
        *pending = Some(url);
    }
    // The pending slot also covers events arriving before the frontend listener is ready.
    let _ = app.emit_to("main", "native-file-opened", ());
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.show();
        let _ = window.set_focus();
    }
}

fn display_path(path: &Path) -> String {
    path.to_string_lossy().replace('\\', "/")
}

#[derive(Serialize)]
struct SelectedEntry {
    kind: &'static str,
    path: String,
}

#[tauri::command]
async fn pick_entry(
    app: tauri::AppHandle,
    window: tauri::WebviewWindow,
) -> Result<Option<SelectedEntry>, String> {
    tauri::async_runtime::spawn_blocking(move || {
        #[cfg(target_os = "macos")]
        let selected = native_picker::pick_entry(window)?;
        // Keep the existing file picker on other platforms; the directory shortcut remains available.
        #[cfg(not(target_os = "macos"))]
        let selected = {
            let _ = window;
            app.dialog()
                .file()
                .add_filter("Markdown / JSON / HTML / PDF", &["md", "MD", "markdown", "MARKDOWN", "json", "JSON", "html", "HTML", "htm", "HTM", "pdf", "PDF"])
                .blocking_pick_file()
                .map(|path| path.into_path().map_err(|_| "不支持此文件地址"))
                .transpose()?
        };
        selected
            .map(|path| {
                let canonical = path.canonicalize().map_err(|_| "无法访问所选路径")?;
                let directory = canonical.is_dir();
                if !directory
                    && (!canonical.is_file() || !matches!(file_kind(&canonical), "markdown" | "json" | "html" | "pdf"))
                {
                    return Err("请选择 Markdown、JSON、HTML、PDF 文件或目录".into());
                }
                let path = app.state::<Access>().grant(&canonical, directory)?;
                Ok(SelectedEntry {
                    kind: if directory { "directory" } else { "file" },
                    path,
                })
            })
            .transpose()
    })
    .await
    .map_err(|_| "导入选择器启动失败")?
}

#[tauri::command]
async fn pick_directory(app: tauri::AppHandle) -> Result<Option<String>, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let selected = app.dialog().file().blocking_pick_folder();
        selected
            .map(|path| {
                let path = path.into_path().map_err(|_| "不支持此目录地址")?;
                app.state::<Access>().grant(&path, true)
            })
            .transpose()
    })
    .await
    .map_err(|_| "目录选择器启动失败")?
}

fn file_kind(path: &Path) -> &'static str {
    match path
        .extension()
        .and_then(|value| value.to_str())
        .unwrap_or("")
        .to_ascii_lowercase()
        .as_str()
    {
        "md" | "markdown" => "markdown",
        "json" => "json",
        "html" | "htm" => "html",
        "pdf" => "pdf",
        "png" | "jpg" | "jpeg" | "gif" | "webp" | "avif" | "svg" => "image",
        _ => "other",
    }
}

#[derive(Serialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
enum Content {
    Markdown {
        path: String,
        text: String,
    },
    Json {
        path: String,
        text: String,
    },
    Html {
        path: String,
        text: String,
    },
    Pdf {
        path: String,
        base64: String,
    },
    Image {
        path: String,
        #[serde(rename = "dataUrl")]
        data_url: String,
    },
}

#[derive(Serialize)]
struct VersionedContent {
    #[serde(flatten)]
    content: Content,
    revision: String,
}

#[tauri::command]
async fn read_file(
    path: String, known_revision: Option<String>, app: tauri::AppHandle,
) -> Result<Option<VersionedContent>, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let canonical = app.state::<Access>().authorize(Path::new(&path))?;
        let kind = file_kind(&canonical);
        if kind == "other" {
            return Err("不支持此文件类型".into());
        }
        let file = File::open(&canonical).map_err(|_| "无法读取文件")?;
        let metadata = file.metadata().map_err(|_| "无法检查文件")?;
        if !metadata.is_file() || metadata.len() > MAX_FILE_BYTES {
            return Err("仅支持不超过 32 MiB 的普通文件".into());
        }
        let modified = metadata.modified().map_err(|_| "无法检查修改时间")?;
        let revision = format!("{modified:?}:{}", metadata.len());
        if known_revision.as_deref() == Some(revision.as_str()) {
            return Ok(None);
        }
        let mut bytes = Vec::new();
        file.take(MAX_FILE_BYTES + 1)
            .read_to_end(&mut bytes)
            .map_err(|_| "读取文件失败")?;
        if bytes.len() as u64 > MAX_FILE_BYTES {
            return Err("文件超过 32 MiB".into());
        }
        let content = if kind == "pdf" {
            Content::Pdf { path, base64: STANDARD.encode(bytes) }
        } else if matches!(kind, "markdown" | "json" | "html") {
            let text = String::from_utf8(bytes).map_err(|_| "文本文件必须使用 UTF-8 编码")?;
            if kind == "html" {
                Content::Html { path, text }
            } else if kind == "json" {
                Content::Json { path, text }
            } else {
                Content::Markdown { path, text }
            }
        } else {
            let extension = canonical
                .extension()
                .and_then(|v| v.to_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            let mime = match extension.as_str() {
                "svg" => "image/svg+xml",
                "jpg" | "jpeg" => "image/jpeg",
                "gif" => "image/gif",
                "webp" => "image/webp",
                "avif" => "image/avif",
                _ => "image/png",
            };
            Content::Image {
                path,
                data_url: format!("data:{mime};base64,{}", STANDARD.encode(bytes)),
            }
        };
        Ok(Some(VersionedContent { content, revision }))
    })
    .await
    .map_err(|_| "文件读取任务失败")?
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Entry {
    name: String,
    path: String,
    #[serde(rename = "type")]
    kind: &'static str,
    file_kind: Option<&'static str>,
    children: Option<Vec<Entry>>,
}

fn walk(
    root: &Path,
    directory: &Path,
    depth: usize,
    files_only: bool,
) -> Result<Vec<Entry>, String> {
    if depth > MAX_DEPTH {
        return Err("目录层级超过 32 层，请选择更小的目录".into());
    }
    let mut entries = Vec::new();
    for entry in fs::read_dir(directory).map_err(|_| "无法读取目录，请检查权限")? {
        let entry = entry.map_err(|_| "无法读取目录条目")?;
        let file_type = entry.file_type().map_err(|_| "无法检查目录条目")?;
        // Do not follow links, special devices or sockets while traversing user directories.
        if file_type.is_symlink()
            || (!file_type.is_file() && (files_only || !file_type.is_dir()))
        {
            continue;
        }
        let path = entry.path();
        let canonical = path.canonicalize().map_err(|_| "目录条目已不可访问")?;
        if !canonical.starts_with(root) {
            return Err("拒绝读取目录外的条目".into());
        }
        let directory = file_type.is_dir();
        entries.push(Entry {
            name: entry.file_name().to_string_lossy().into_owned(),
            path: display_path(path.strip_prefix(root).map_err(|_| "目录路径无效")?),
            kind: if directory { "directory" } else { "file" },
            file_kind: if directory {
                None
            } else {
                Some(file_kind(&path))
            },
            children: if directory {
                Some(walk(root, &canonical, depth + 1, files_only)?)
            } else {
                None
            },
        });
    }
    entries.sort_by(|a, b| {
        (a.kind != "directory")
            .cmp(&(b.kind != "directory"))
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    Ok(entries)
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Directory {
    status: &'static str,
    root_name: String,
    entries: Vec<Entry>,
}

#[tauri::command]
async fn read_directory(path: String, files_only: Option<bool>, app: tauri::AppHandle) -> Result<Directory, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let root = app.state::<Access>().authorize(Path::new(&path))?;
        if !root.is_dir() {
            return Err("此路径不是目录".into());
        }
        Ok(Directory {
            status: "granted",
            root_name: display_path(&root),
            entries: walk(&root, &root, 0, files_only.unwrap_or(false))?,
        })
    })
    .await
    .map_err(|_| "目录读取任务失败")?
}

#[tauri::command]
async fn resolve_link_target(
    source: String, path: String, app: tauri::AppHandle,
) -> Result<Option<SelectedEntry>, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let access = app.state::<Access>();
        let source = access.authorize(Path::new(&source))?;
        if !source.is_file() {
            return Err("链接来源必须是已授权的文件".into());
        }
        let canonical = Path::new(&path).canonicalize().map_err(|_| "链接目标不存在或不可访问")?;
        let directory = canonical.is_dir();
        if !directory && (!canonical.is_file() || file_kind(&canonical) == "other") {
            return Err("阅读器不支持此链接目标的文件类型".into());
        }
        if access.authorize(&canonical).is_err() {
            let description = if directory { "此文件夹及其内容" } else { "此文件" };
            let approved = app.dialog()
                .message(format!("文档链接请求访问{description}：\n{}\n\n是否允许阅读器访问？", display_path(&canonical)))
                .title("打开本地链接")
                .buttons(tauri_plugin_dialog::MessageDialogButtons::OkCancelCustom(
                    "允许并打开".into(), "取消".into(),
                ))
                .blocking_show();
            if !approved {
                return Ok(None);
            }
            // Grant only the explicitly confirmed target, never a linked file's parent.
            access.grant(&canonical, directory)?;
        }
        Ok(Some(SelectedEntry {
            kind: if directory { "directory" } else { "file" },
            path: display_path(&canonical),
        }))
    }).await.map_err(|_| "打开链接任务失败")?
}

#[tauri::command]
fn open_external(url: String, app: tauri::AppHandle) -> Result<(), String> {
    let parsed = tauri::Url::parse(&url).map_err(|_| "链接无效")?;
    match parsed.scheme() {
        "http" | "https" if parsed.host_str().is_some() => {},
        "mailto" | "tel" | "sms" if !parsed.path().is_empty() => {},
        _ => return Err(format!("不支持打开 {} 协议的链接", parsed.scheme())),
    }
    app.opener()
        .open_url(parsed.to_string(), None::<&str>)
        .map_err(|_| "无法打开外部链接".into())
}

#[tauri::command]
async fn installed_font_families(window: tauri::WebviewWindow) -> Result<Vec<String>, String> {
    #[cfg(target_os = "macos")]
    {
        tauri::async_runtime::spawn_blocking(move || {
            let (sender, receiver) = std::sync::mpsc::channel();
            window
                .run_on_main_thread(move || {
                    let result = objc2::MainThreadMarker::new()
                        .ok_or("读取系统字体需要主线程")
                        .map(|main_thread| {
                            objc2_app_kit::NSFontManager::sharedFontManager(main_thread)
                                .availableFontFamilies()
                                .iter()
                                .map(|family| family.to_string())
                                .collect()
                        });
                    let _ = sender.send(result);
                })
                .map_err(|_| "无法读取系统字体")?;
            receiver.recv().map_err(|_| "无法读取系统字体")?
        })
        .await
        .map_err(|_| "无法读取系统字体")?
        .map_err(String::from)
    }
    #[cfg(not(target_os = "macos"))]
    {
        let _ = window;
        Err("当前平台无法读取系统字体列表".into())
    }
}

#[tauri::command]
fn updater_configured(app: tauri::AppHandle) -> bool {
    let Some(config) = app.config().plugins.0.get("updater") else {
        return false;
    };
    let has_key = config
        .get("pubkey")
        .and_then(serde_json::Value::as_str)
        .is_some_and(|key| !key.trim().is_empty());
    let has_endpoint = config
        .get("endpoints")
        .and_then(serde_json::Value::as_array)
        .is_some_and(|endpoints| !endpoints.is_empty());
    has_key && has_endpoint
}

struct NavigationMenu {
    back: MenuItem<tauri::Wry>,
    forward: MenuItem<tauri::Wry>,
}

#[tauri::command]
fn set_navigation_state(
    menu: tauri::State<'_, NavigationMenu>,
    can_back: bool,
    can_forward: bool,
) -> Result<(), String> {
    menu.back.set_enabled(can_back).map_err(|error| error.to_string())?;
    menu.forward.set_enabled(can_forward).map_err(|error| error.to_string())
}

fn local_view_navigation(app: &tauri::AppHandle, settings: bool) -> impl Fn(&tauri::Url) -> bool + Send + 'static {
    let dev_url = if cfg!(not(feature = "custom-protocol")) {
        app.config().build.dev_url.clone()
    } else {
        None
    };
    move |url| {
        let local_origin = (url.scheme() == "tauri" && url.host_str() == Some("localhost"))
            || (matches!(url.scheme(), "http" | "https") && url.host_str() == Some("tauri.localhost"));
        let dev_origin = dev_url.as_ref().is_some_and(|dev| {
            matches!(dev.scheme(), "http" | "https") && url.origin() == dev.origin()
        });
        ((local_origin && url.port().is_none()) || dev_origin)
            && matches!(url.path(), "" | "/" | "/index.html")
            && (url.query() == Some("settings")) == settings
    }
}

#[cfg(not(target_os = "windows"))]
#[tauri::command]
async fn open_settings_window(app: tauri::AppHandle) -> Result<(), String> {
    let (sender, mut receiver) = tauri::async_runtime::channel(1);
    let window_app = app.clone();
    app.run_on_main_thread(move || {
        let _ = sender.try_send(show_settings_window(&window_app));
    })
    .map_err(|error| error.to_string())?;
    receiver.recv().await.ok_or("无法打开设置窗口")?.map_err(|error| error.to_string())
}

#[cfg(target_os = "windows")]
#[tauri::command]
async fn open_settings_window(app: tauri::AppHandle) -> Result<(), String> {
    // WebView2 creation must run off the UI thread. Serialize simultaneous open requests.
    static OPEN_LOCK: Mutex<()> = Mutex::new(());
    let _guard = OPEN_LOCK.lock().map_err(|_| "无法打开设置窗口")?;
    show_settings_window(&app).map_err(|error| error.to_string())
}

fn show_settings_window(app: &tauri::AppHandle) -> tauri::Result<()> {
    if let Some(window) = app.get_webview_window("settings") {
        window.unminimize()?;
        return window.set_focus();
    }
    tauri::WebviewWindowBuilder::new(app, "settings", tauri::WebviewUrl::App("index.html?settings".into()))
        .title("Nacre 设置")
        .inner_size(620.0, 760.0)
        .min_inner_size(380.0, 400.0)
        .center()
        .on_new_window(|_, _| tauri::webview::NewWindowResponse::Deny)
        .on_navigation(local_view_navigation(app, true))
        .build()?;
    Ok(())
}

fn main() {
    tauri::Builder::default()
        .manage(PendingOpen::default())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .plugin(
            tauri_plugin_opener::Builder::new()
                .open_js_links_on_click(false)
                .build(),
        )
        .on_menu_event(|app, event| {
            if let Some(settings) = app.get_webview_window("settings") {
                if settings.is_focused().unwrap_or(false) {
                    if event.id().as_ref() == "document-close-tab" {
                        let _ = settings.close();
                        return;
                    }
                    if matches!(event.id().as_ref(), "document-back" | "document-forward") {
                        return;
                    }
                }
            }
            let direction = match event.id().as_ref() {
                "document-close-tab" => {
                    let _ = app.emit_to("main", "document-close-tab", ());
                    return;
                }
                "document-back" => "back",
                "document-forward" => "forward",
                _ => return,
            };
            let _ = app.emit_to("main", "document-navigation", direction);
        })
        .on_window_event(|window, event| {
            if window.label() == "main" && matches!(event, tauri::WindowEvent::Destroyed) {
                let app = window.app_handle().clone();
                let close_app = app.clone();
                let _ = app.run_on_main_thread(move || {
                    if let Some(settings) = close_app.get_webview_window("settings") {
                        let _ = settings.close();
                    }
                });
            }
        })
        .setup(|app| {
            let menu = Menu::default(app.handle())?;
            #[cfg(target_os = "macos")]
            {
                use tauri::menu::{PredefinedMenuItem, WINDOW_SUBMENU_ID};

                let close_window_label = PredefinedMenuItem::close_window(app, None)?.text()?;
                let close_tab = MenuItem::with_id(
                    app, "document-close-tab", "关闭标签页", true, Some("Cmd+W"),
                )?;
                // Tauri puts the native Close command in both File and Window.
                for item in menu.items()? {
                    let Some(submenu) = item.as_submenu() else {
                        continue;
                    };
                    for (index, entry) in submenu.items()?.into_iter().enumerate() {
                        let Some(predefined) = entry.as_predefined_menuitem() else {
                            continue;
                        };
                        if predefined.text()? != close_window_label {
                            continue;
                        }
                        submenu.remove_at(index)?;
                        if submenu.id().as_ref() == WINDOW_SUBMENU_ID {
                            // The separator immediately precedes Close in the default Window menu.
                            submenu.remove_at(index - 1)?;
                        } else {
                            submenu.insert(&close_tab, index)?;
                        }
                        break;
                    }
                }
            }
            let back = MenuItem::with_id(app, "document-back", "后退", false, Some("CmdOrCtrl+["))?;
            let forward = MenuItem::with_id(app, "document-forward", "前进", false, Some("CmdOrCtrl+]"))?;
            menu.append(&Submenu::with_items(app, "导航", true, &[&back, &forward])?)?;
            app.set_menu(menu)?;
            app.manage(NavigationMenu { back, forward });
            let data = app.path().app_data_dir()?;
            fs::create_dir_all(&data)?;
            let store = data.join("grants.json");
            let grants = if store.exists() {
                serde_json::from_slice(&fs::read(&store)?)?
            } else {
                Grants::default()
            };
            app.manage(Access {
                grants: Mutex::new(grants),
                store,
            });
            let window = tauri::WebviewWindowBuilder::new(
                app,
                "main",
                tauri::WebviewUrl::App("index.html".into()),
            )
            .title("Nacre")
            .inner_size(1200.0, 820.0)
            .min_inner_size(640.0, 480.0)
            .on_new_window(|_, _| tauri::webview::NewWindowResponse::Deny)
            .on_navigation(local_view_navigation(app.handle(), false));
            #[cfg(target_os = "macos")]
            let window = window
                .title_bar_style(tauri::TitleBarStyle::Overlay)
                .hidden_title(true)
                .traffic_light_position(tauri::LogicalPosition::new(20.0, 40.0))
                .initialization_script(
                    "document.addEventListener('DOMContentLoaded', () => document.documentElement.classList.add('folio-macos'));",
                );
            window.build()?;
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            pick_entry,
            pick_directory,
            read_file,
            read_directory,
            open_external,
            resolve_link_target,
            take_opened_file,
            installed_font_families,
            open_settings_window,
            updater_configured,
            set_navigation_state
        ])
        .build(tauri::generate_context!())
        .expect("failed to build Nacre")
        .run(|_app, _event| {
            #[cfg(target_os = "macos")]
            if let tauri::RunEvent::Opened { urls } = _event {
                // A single-window reader displays the last document in a multi-file request.
                if let Some(url) = urls.into_iter().last() {
                    receive_opened_file(_app, url);
                }
            }
        });
}
