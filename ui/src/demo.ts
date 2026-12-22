import projects from './demo-projects.json'
import type { Commit, Device, History, Project, RepoNotes, Result, Sync } from './theia'

/** Kleine App-Icons nur für die Browser-Vorschau. In Theia kommen die echten vom Mac. */
const icon = (bg: string, mark: string) =>
  `data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect width="32" height="32" rx="7" fill="${bg}"/>${mark}</svg>`)}`

export const demoApps: Result[] = [
  { kind: 'app', id: 'vscode', title: 'Visual Studio Code', icon: icon('#0078d4', '<path fill="#fff" d="M22.5 6.2 12.8 16l9.7 9.8 3.3-1.6V7.8zM9.2 10.4 6 12.1v7.8l3.2 1.7 6.4-5.6z"/>') },
  { kind: 'app', id: 'ghostty', title: 'Ghostty', icon: icon('#1b1b1f', '<path fill="#f4f4f5" d="M8 11.2c0-2.4 3.4-4.2 8-4.2s8 1.8 8 4.2v8.2c0 1.3-1.2 2.2-2.4 1.6L16 18.2l-5.6 2.8C9.2 21.6 8 20.7 8 19.4z"/><circle cx="13" cy="13.2" r="1.3" fill="#1b1b1f"/><circle cx="19" cy="13.2" r="1.3" fill="#1b1b1f"/>') },
  { kind: 'app', id: 'safari', title: 'Safari', icon: icon('#1d8cf8', '<circle cx="16" cy="16" r="8.2" fill="none" stroke="#fff" stroke-width="1.6"/><path fill="#ff3b30" d="M16 16 21.4 10.2 18.2 17.6z"/><path fill="#fff" d="M16 16 10.6 21.8 13.8 14.4z"/>') },
  { kind: 'app', id: 'finder', title: 'Finder', icon: icon('#2aa8f0', '<path fill="#fff" d="M7 9.5h18v13H7z" opacity=".2"/><circle cx="12.2" cy="15" r="1.5" fill="#fff"/><circle cx="19.8" cy="15" r="1.5" fill="#fff"/><path fill="none" stroke="#fff" stroke-width="1.5" d="M12 20.2c1.4 1.4 6.6 1.4 8 0"/>') },
  { kind: 'app', id: 'notes', title: 'Notizen', icon: icon('#f5c518', '<path fill="#fff" d="M9 7.5h14v17H9z"/><path stroke="#c9a000" stroke-width="1.4" d="M12 12h8M12 16h8M12 20h5"/>') },
  { kind: 'app', id: 'calendar', title: 'Kalender', icon: icon('#ff3b30', '<path fill="#fff" d="M8 10h16v14H8z"/><path fill="#ff3b30" d="M8 10h16v4H8z"/><path fill="#fff" d="M11 7.5h2V12h-2zm8 0h2V12h-2z"/>') },
  { kind: 'app', id: 'music', title: 'Musik', icon: icon('#fc3c44', '<path fill="#fff" d="M20.5 8.2v11.1a3.1 3.1 0 1 1-1.6-2.7V11l-6.2 1.5v8.2a3.1 3.1 0 1 1-1.6-2.7V10.4z"/>') },
  { kind: 'app', id: 'settings', title: 'Systemeinstellungen', icon: icon('#8e8e93', '<circle cx="16" cy="16" r="3.2" fill="#fff"/><path fill="#fff" d="M15 6.5h2l.4 2.3 2 .8 1.8-1.5 1.4 1.4-1.5 1.8.8 2 2.3.4v2l-2.3.4-.8 2 1.5 1.8-1.4 1.4-1.8-1.5-2 .8-.4 2.3h-2l-.4-2.3-2-.8-1.8 1.5-1.4-1.4 1.5-1.8-.8-2L6.5 17v-2l2.3-.4.8-2-1.5-1.8 1.4-1.4 1.8 1.5 2-.8z"/>') },
]

// Beispieldaten für die Ansicht im Browser: einige eigene Repos, erfundene Gerätestände.
const DEVICES: Record<string, Partial<Record<Device, { base: number; own?: Commit[] }>>> = {
  Theia: { mac: { base: 0 } },
  'aesthetic-art-site': {
    mac: { base: 1 },
    win: {
      base: 1,
      own: [
        { text: 'Raum: Licht einstellen', date: '2026-12-09T18:10:00Z' },
        { text: 'Raum: Kamera glätten', date: '2026-12-08T20:15:00Z' },
      ],
    },
  },
  MusicLab: { mac: { base: 0, own: [{ text: 'Neue Drum-Presets', date: '2026-10-11T15:30:00Z' }] }, win: { base: 3 } },
}

function sync(name: string): Sync {
  const mac = DEVICES[name]?.mac
  return !mac ? 'remote' : !mac.base ? 'current' : mac.own ? 'diverged' : 'outdated'
}
/** Öffentliche Demo-Repos, deren GitHub-Karte den Namen schon trägt. Der Rest ist privat. */
const PUBLIC = new Set(['aesthetic-art-site', 'T1APP', 'T1APP_ESP', 'musix', 'Webdev'])
export const demoProjects: Project[] = projects.map((p) => ({ ...p, id: p.name, sync: sync(p.name), busy: false, privat: !PUBLIC.has(p.name) }))

export function demoHistory(p: Project): History {
  const devices: History['devices'] = {}
  for (const [device, d] of Object.entries(DEVICES[p.name] ?? {})) devices[device as Device] = { base: d.base, own: d.own ?? [] }
  return { trunk: p.commits, onServer: true, devices }
}

const NOTES: Record<string, RepoNotes> = {
  Theia: {
    about: 'Eigener Spotlight-Ersatz für macOS, Oberfläche mit shadcn/ui, dahinter eine kleine Swift-Hülle.',
    todos: ['Autostart einrichten', 'Windows-Stand über IRIS', 'Archiv und Eingang mit Gaia'],
  },
  MusicLab: {
    about: 'One page for live-coding music (Strudel) and visuals (Hydra) together, built for someone who has used neither: guided start, choosers instead of syntax, a song timeline, a drum machine, a synth and live recording from a MIDI keyboard.',
    todos: ['Neue Drum-Presets auf GitHub bringen'],
  },
}
export const demoAbout = (p: Project): RepoNotes => NOTES[p.name] ?? { about: p.lang ? `${p.lang}-Projekt auf GitHub.` : '', todos: [] }
