fn main() {
    tauri_build::try_build(tauri_build::Attributes::new().app_manifest(
        tauri_build::AppManifest::new().commands(&[
            "pick_entry",
            "pick_directory",
            "read_file",
            "read_directory",
            "open_external",
            "resolve_link_target",
            "take_opened_file",
            "installed_font_families",
            "open_settings_window",
            "updater_configured",
            "set_navigation_state",
        ]),
    ))
    .expect("failed to build Tauri application");
}
