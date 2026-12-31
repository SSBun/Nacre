import { Table, TableCell, TableHeader, TableRow } from '@tiptap/extension-table';
import type { Node as PMNode } from '@tiptap/pm/model';

// A pipe cell contains one line of inline Markdown. Keep block commands out of cells.
export const tableExtensions = [
  Table.configure({renderWrapper: true}), TableRow,
  TableHeader.extend({content: 'paragraph'}), TableCell.extend({content: 'paragraph'}),
];

// Retain optional outer pipes, padding, escaped pipes and the original separator row.
function ranges(line: string) {
  const pipes: number[] = [];
  for (let i = 0; i < line.length; i++) {
    if (line[i] === '\\') i++;
    else if (line[i] === '|') pipes.push(i);
  }
  if (!pipes.length || line.slice(0, pipes[0]).trim()) pipes.unshift(-1);
  if (line.slice(pipes[pipes.length - 1] + 1).trim()) pipes.push(line.length);
  return pipes.slice(1).map((end, i) => ({start: pipes[i] + 1, end}));
}

export function writeTable(table: PMNode, original: PMNode, raw: string, encode: (paragraph: PMNode) => string) {
  const newline = raw.match(/\r\n?|\n/)?.[0] ?? '\n';
  const lines = raw.split(/(\r\n?|\n)/);
  const cellText = (cell: PMNode) => encode(cell.child(0)).replace(/[\r\n]+/g, ' ')
    .replace(/\\\\|\\\||\|/g, token => token === '|' ? '\\|' : token);
  table.forEach((row, _, r) => {
    const lineIndex = r === 0 ? 0 : (r + 1) * 2;
    if (r >= original.childCount) {
      const cells: string[] = [];
      row.forEach(cell => cells.push(cellText(cell)));
      lines.push(newline, `| ${cells.join(' | ')} |`);
      return;
    }
    const before = original.child(r);
    if (row.eq(before)) return;
    let line = lines[lineIndex];
    const spans = ranges(line);
    for (let c = row.childCount - 1; c >= 0; c--) {
      const cell = row.child(c);
      if (cell.eq(before.child(c))) continue;
      const value = cellText(cell);
      if (!spans[c]) {
        const extra = Array.from({length: c - spans.length + 1}, (_, i) => cellText(row.child(spans.length + i)));
        line += `${line.trimEnd().endsWith('|') ? '' : '|'} ${extra.join(' | ')} |`;
        c = spans.length;
        continue;
      }
      const {start, end} = spans[c];
      const old = line.slice(start, end);
      const padded = old.trim() ? old.replace(/\S.*\S|\S/, () => value) : ` ${value} `;
      line = line.slice(0, start) + padded + line.slice(end);
    }
    // An empty edge cell would turn its adjacent separator into an outer pipe.
    if (spans.length && spans[spans.length - 1].end === lines[lineIndex].length &&
        !row.lastChild?.textContent && spans.length === row.childCount) line += '|';
    if (spans[0]?.start === 0 && !row.firstChild?.textContent) line = '|' + line;
    lines[lineIndex] = line;
  });
  return lines.join('');
}
