import { useEffect, useState, useSyncExternalStore } from 'react'
import { demoAbout, demoApps, demoHistory, demoProjects } from './demo'
import { quickIntent } from './intent'

export type Commit = { text: string; date: string; sha?: string }
/** remote: nur auf GitHub. diverged: Mac und GitHub haben beide eigene Commits. */
export type Sync = 'remote' | 'checking' | 'unknown' | 'current' | 'outdated' | 'diverged'
export type Project = { id: string; name: string; lang: string; date?: string; sync: Sync; busy: boolean; privat?: boolean; commits: Commit[] }
export type State = { projects: Project[]; loading: boolean; message?: string }

export type Device = 'mac' | 'win'
/** base: Stelle im Stamm, an der das Gerät steht oder abzweigt. own: Commits, die es nur dort gibt. */
export type History = { trunk: Commit[]; onServer: boolean; devices: Partial<Record<Device, { base: number | null; own: Commit[] }>> }
export type Result = { kind: 'app' | 'project' | 'web' | 'page' | 'inbox' | 'planer'; id: string; title: string; icon?: string }
export type AskReply = { reply: string; navigate?: string; filter?: string; results?: Result[]; reload?: boolean; engine?: string }
export type RepoNotes = { about: string; todos: string[] }
export type Opener = 'standard' | 'vscode' | 'grok' | 'xcode' | 'claude'
export type InboxItem = { id: string; from: string; title: string; action: string; kind?: string; start?: string; end?: string; text?: string; chat_id?: string; vorhaben?: string }

const INBOX_KIND: Record<string, string> = {
  termin: 'Termin', idee: 'Idee', aufgabe: 'Aufgabe', notiz: 'Notiz', vorschlag: 'Vorschlag',
}
const MONTHS = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember']

/** ISO-Tag als 7. Februar 2027. */
export function dayLabel(value: string) {
  const parts = value.split('-').map(Number)
  if (parts.length !== 3 || parts.some((n) => !n)) return value
  return `${parts[2]}. ${MONTHS[parts[1] - 1]} ${parts[0]}`
}

/** Klare Zeile wie „Termin: Konzert in Köln am 7. Februar 2027, fest“. */
export function inboxHeadline(item: InboxItem) {
  const label = item.kind && INBOX_KIND[item.kind] ? INBOX_KIND[item.kind] : ''
  let subject = item.title
  if (item.kind === 'termin' && item.start) {
    const when = item.end && item.end !== item.start ? `${dayLabel(item.start)} – ${dayLabel(item.end)}` : dayLabel(item.start)
    subject = `${subject} am ${when}, fest`
  }
  return label ? `${label}: ${subject}` : subject
}

/** Kontext unter der Zeile, wenn er mehr sagt als der Titel. */
export function inboxContext(item: InboxItem) {
  const text = item.text?.trim() ?? ''
  if (!text || text === item.title) return ''
  return text
}

/** Oberkategorie eines Punkts, sonst leer. */
export function vorhabenOf(item: InboxItem) {
  return item.vorhaben?.trim() ?? ''
}

/** Punkte derselben Oberkategorie zusammen, der Rest bleibt einzeln. */
export function groupByVorhaben(items: InboxItem[]) {
  const groups: { name: string; items: InboxItem[] }[] = []
  const index = new Map<string, InboxItem[]>()
  const loose: InboxItem[] = []
  for (const item of items) {
    const name = vorhabenOf(item)
    if (!name) { loose.push(item); continue }
    let list = index.get(name)
    if (!list) {
      list = []
      index.set(name, list)
      groups.push({ name, items: list })
    }
    list.push(item)
  }
  return { groups, loose }
}
/** Stand der Angaben von Gaia: Termine, Ideen, Aufgaben, Notizen. */
export type InboxLink = 'loading' | 'live' | 'error'

declare global {
  interface Window {
    webkit?: { messageHandlers?: { theia?: { postMessage(message: object): Promise<unknown> } } }
    theiaReceive?: (json: string) => void
    theiaRemote?: (json: string) => void
    theiaShown?: () => void
    theiaHidden?: () => void
  }
}

/** Nur in Theia vorhanden. Im Browser zeigt die Seite Beispieldaten und startet nichts. */
const native = window.webkit?.messageHandlers?.theia
export const isDemo = !native

let state: State = native ? { projects: [], loading: true } : { projects: demoProjects, loading: false }
const listeners = new Set<() => void>()
function receive(json: string) {
  state = JSON.parse(json)
  listeners.forEach((l) => l())
}
function setState(next: State) {
  state = next
  listeners.forEach((l) => l())
}
export function useTheiaState() {
  return useSyncExternalStore((l) => { listeners.add(l); return () => listeners.delete(l) }, () => state)
}

function call(method: string, value = '', extra = {}) {
  return native ? native.postMessage({ method, value, ...extra }) : Promise.resolve(null)
}

export const launch = (p: Project, opener: Opener = 'standard', update = false) => call('launch', p.id, { opener, update })
export const showInFinder = (p: Project) => call('finder', p.id)
export const showOnGitHub = (p: Project) => call('github', p.id)
export const hide = () => call('hide')
export const openResult = (r: Result) => call(r.kind, r.id)

const NAME = /^[A-Za-z0-9._-]+$/
/** Legt das Repo auf GitHub an und klont es. Im Browser nur in der Beispielliste. */
export async function createProject(name: string, privat: boolean): Promise<string> {
  const clean = name.trim()
  if (!NAME.test(clean)) throw new Error('Ungültiger Name')
  if (native) return (await call('create', clean, { private: privat })) as string
  if (state.projects.some((p) => p.name.toLowerCase() === clean.toLowerCase())) throw new Error('Gibt es schon')
  const project: Project = { id: clean, name: clean, lang: '', date: new Date().toISOString(), sync: 'current', busy: false, privat, commits: [] }
  setState({ ...state, projects: [project, ...state.projects] })
  return project.id
}

export async function listApps(): Promise<Result[]> {
  if (native) return JSON.parse((await call('apps')) as string)
  return demoApps
}

const DEMO_INBOX: InboxItem[] = [
  { id: 'demo-band', from: 'Termin · Claude-Chat, 2026-12-19', title: 'Konzert in Köln', action: 'In den Kalender', kind: 'termin', start: '2027-03-20', chat_id: 'chat-band-2026-12-19', text: 'Aus dem Chat über Konzerte 2027. Der Termin ist fest geplant.' },
  { id: 'demo-nfc', from: 'Idee · Claude-Chat, 2026-12-18', title: 'Plattenspieler-Logger mit NFC-Tags', action: 'Als Idee', kind: 'idee', chat_id: 'chat-nfc-2026-12-18', text: 'Die Idee: jede Platte bekommt einen NFC-Tag, der Spieler erkennt sie beim Auflegen. So lässt sich später sehen, was lief, ohne die Hülle zu scannen.' },
  { id: 'demo-tickets', from: 'Aufgabe · Claude-Chat, 2026-12-18', title: 'Tickets für die Messe prüfen', action: 'Als Aufgabe', kind: 'aufgabe', chat_id: 'chat-tickets-2026-12-18', text: 'Offen ist, ob die Tickets für die Messe schon da sind. Die Frist läuft, deshalb soll das vor dem nächsten Schritt geprüft werden.' },
  { id: 'demo-zug', from: 'Aufgabe · Claude-Chat, 2026-12-17', title: 'Zugtickets nach Italien prüfen', action: 'Als Aufgabe', kind: 'aufgabe', chat_id: 'chat-zug-2026-12-17', vorhaben: 'Italien-Urlaub', text: 'Die Zugtickets für den Italien-Urlaub im Frühjahr sind noch offen.' },
  { id: 'demo-rad', from: 'Idee · Claude-Chat, 2026-12-16', title: 'Radtour am Gardasee', action: 'Als Idee', kind: 'idee', chat_id: 'chat-rad-2026-12-16', vorhaben: 'Italien-Urlaub', text: 'Mit Zug und eigenem Rad rund um den See, Übernachtung in kleinen Pensionen.' },
  { id: 'demo-backup', from: 'Notiz · Claude-Chat, 2026-12-17', title: 'Backup-Platte für den Home-PC', action: 'Als Notiz', kind: 'notiz', chat_id: 'chat-backup-2026-12-17', text: 'Der Home-PC braucht eine eigene Platte für das Backup. Ohne sie liegen die lokalen Daten nur auf der internen Festplatte.' },
  { id: 'demo-kueche', from: 'Idee · Claude-Chat, 2026-12-15', title: 'Kochfeld auf der Holzplatte', action: 'Als Idee', kind: 'idee', chat_id: 'chat-kueche-2026-12-15', vorhaben: 'Küche', text: 'Mobiles Kochfeld auf der Holzplatte statt fester Einbau.' },
  { id: 'demo-verein', from: 'Aufgabe · Claude-Chat, 2026-12-14', title: 'Mitgliedsantrag abschicken', action: 'Als Aufgabe', kind: 'aufgabe', chat_id: 'chat-verein-2026-12-14', vorhaben: 'Verein', text: 'Antrag an den Verein, Telefonnummer vorher prüfen.' },
  { id: 'demo-bergen', from: 'Aufgabe · Claude-Chat, 2026-12-13', title: 'Unterkunft in Bergen wählen', action: 'Als Aufgabe', kind: 'aufgabe', chat_id: 'chat-bergen-2026-12-13', vorhaben: 'Norwegen', text: 'Drei Unterkünfte stehen zur Auswahl.' },
  { id: 'demo-art', from: 'Termin · Claude-Chat, 2026-12-09', title: 'Kunstmesse 2027', action: 'In den Kalender', kind: 'termin', start: '2027-04-15', chat_id: 'chat-art-2026-12-09', vorhaben: 'Kunst', text: 'Kunstmesse, Erinnerung für Tickets und Anreise.' },
  { id: 'demo-roadmap', from: 'Vorschlag von Claude · Claude-Chat, 2026-12-16', title: 'Die Beamer-App sollte aktueller werden', action: 'Merken', kind: 'vorschlag', chat_id: 'chat-roadmap-2026-12-16', text: 'Du arbeitest am Beamer-Projekt, die Fernbedienung ist aber noch nicht fertig. Claude hat vorgeschlagen, die App daran anzupassen.' },
]

const DEMO_PLANER: InboxItem[] = [
  { id: 'demo-call', from: 'Termin · Claude-Chat, 2026-12-18', title: 'Kurzes Gespräch mit der Band', action: 'In den Kalender', kind: 'termin', start: '2026-12-20', chat_id: 'chat-call-2026-12-18', text: 'Am Sonntag kurz abstimmen, wer die Probe vorbereitet.' },
  { id: 'demo-mix', from: 'Aufgabe · Claude-Chat, 2026-12-17', title: 'Rohmix vom letzten Set sichern', action: 'Als Aufgabe', kind: 'aufgabe', chat_id: 'chat-mix-2026-12-17', text: 'Der Rohmix liegt noch nur auf dem Laptop. Vor der nächsten Probe sichern.' },
  { id: 'demo-cover', from: 'Idee · Claude-Chat, 2026-12-15', title: 'Cover für die neue EP', action: 'Als Idee', kind: 'idee', chat_id: 'chat-cover-2026-12-15', text: 'Ein ruhiges Foto vom Proberaum, ohne Schriftzug.' },
  { id: 'demo-licht', from: 'Idee · Claude-Chat, 2026-12-16', title: 'Weniger Licht auf der Bühne', action: 'Als Idee', kind: 'idee', chat_id: 'chat-licht-2026-12-16', text: 'Nur zwei Spots, der Rest bleibt dunkel.' },
  { id: 'demo-kabel', from: 'Notiz · Claude-Chat, 2026-12-14', title: 'Ersatzkabel liegt im Case', action: 'Als Notiz', kind: 'notiz', chat_id: 'chat-kabel-2026-12-14', text: 'Das lange XLR liegt im schwarzen Case, nicht im Rucksack.' },
  { id: 'demo-platte', from: 'Vorschlag von Claude · Claude-Chat, 2026-12-10', title: 'Regal neben dem Fenster', action: 'Merken', kind: 'vorschlag', chat_id: 'chat-platte-2026-12-10', vorhaben: 'Küche', text: 'Ein schmales Regal nutzt die Ecke neben dem Fenster.' },
  { id: 'demo-bb', from: 'Vorschlag von Claude · Claude-Chat, 2026-12-13', title: 'Pensionen für die Radroute', action: 'Merken', kind: 'vorschlag', chat_id: 'chat-bb-2026-12-13', vorhaben: 'Italien-Urlaub', text: 'Kleine Pensionen statt Hotels.' },
  { id: 'demo-zug-ok', from: 'Aufgabe · Claude-Chat, 2026-12-12', title: 'Zugtickets nach Italien', action: 'Als Aufgabe', kind: 'aufgabe', chat_id: 'chat-zug-2026-12-12', vorhaben: 'Italien-Urlaub', text: 'Hin- und Rückfahrt für die Radtour im Frühjahr.' },
  { id: 'demo-anreise', from: 'Termin · Claude-Chat, 2026-12-11', title: 'Anreise Gardasee', action: 'In den Kalender', kind: 'termin', start: '2027-06-12', chat_id: 'chat-anreise-2026-12-11', vorhaben: 'Italien-Urlaub', text: 'Anreise zur Radtour Italien im Mai.' },
]

let demoInbox = [...DEMO_INBOX]
let demoPlaner = [...DEMO_PLANER]

/** Liest GitHub-Repos und den lokalen Abgleich neu. Im Browser bleiben die Beispieldaten. */
export async function reloadRepos() {
  if (native) await call('repos')
}

/** Offene Vorschläge der lokalen KI. Im Browser die Beispieldaten. */
export async function listInbox(): Promise<InboxItem[]> {
  if (native) return JSON.parse((await call('inbox')) as string)
  // Im Browser kurz warten, damit der Ladekreisel beim Neu-Anfragen sichtbar bleibt.
  await new Promise((resolve) => window.setTimeout(resolve, 500))
  return demoInbox
}

/** Letzter gespeicherter Eingang, falls Gaia gerade nicht antwortet. */
export async function listInboxCache(): Promise<InboxItem[]> {
  if (native) return JSON.parse((await call('inboxCache')) as string)
  return []
}

/** Angenommene Punkte für den Planer. Im Browser die Beispieldaten. */
export async function listPlaner(): Promise<InboxItem[]> {
  if (native) return JSON.parse((await call('planer')) as string)
  return demoPlaner
}

/** Letzter gespeicherter Planer, falls Gaia gerade nicht antwortet. */
export async function listPlanerCache(): Promise<InboxItem[]> {
  if (native) return JSON.parse((await call('planerCache')) as string)
  return []
}

/** Annehmen, ablehnen oder rückgängig. Im Browser nur lokal. */
export async function decideInbox(item: InboxItem, state: 'accepted' | 'rejected' | 'open' | 'done') {
  if (native) {
    await call('decide', item.id, { state })
    return
  }
  demoInbox = demoInbox.filter((n) => n.id !== item.id)
  demoPlaner = demoPlaner.filter((n) => n.id !== item.id)
  if (state === 'open') demoInbox = [item, ...demoInbox]
  if (state === 'accepted') demoPlaner = [item, ...demoPlaner]
}

export async function search(text: string): Promise<Result[]> {
  if (native) return JSON.parse((await call('search', text)) as string)
  const q = text.trim().toLowerCase()
  if (!q) return []
  const hits = state.projects.filter((p) => p.name.toLowerCase().includes(q)).slice(0, 8)
  const apps = demoApps.filter((a) => a.title.toLowerCase().includes(q)).slice(0, 4)
  const pages: Result[] = [
    ['projekte', 'Projekte'], ['themen', 'Aktuelle Themen'], ['filter:aufgabe', 'Aufgaben'], ['filter:idee', 'Ideen'],
    ['filter:termin', 'Termine'], ['filter:notiz', 'Notizen'], ['apps', 'Apps'], ['neu', 'Neues Projekt'], ['archiv', 'Archiv'],
  ].filter(([, title]) => title.toLowerCase().includes(q) || q.includes(title.toLowerCase()) || (q.includes('neu') && title === 'Neues Projekt')
    || (q.includes('gedank') && title === 'Aktuelle Themen') || (q.includes('offen') && title === 'Aktuelle Themen')
    || (q.includes('erinner') && title === 'Aktuelle Themen') || (q.includes('eingang') && title === 'Aktuelle Themen')
    || (q.includes('planer') && title === 'Aktuelle Themen'))
    .map(([id, title]) => ({ kind: 'page' as const, id, title }))
  const inbox = demoInbox.filter((n) => n.title.toLowerCase().includes(q) || (n.kind ?? '').includes(q) || (n.vorhaben ?? '').toLowerCase().includes(q))
    .map((n): Result => ({ kind: 'inbox', id: n.id, title: n.vorhaben ? `${n.title} · ${n.vorhaben}` : n.title }))
  const planer = demoPlaner.filter((n) => n.title.toLowerCase().includes(q) || (n.kind ?? '').includes(q) || (n.vorhaben ?? '').toLowerCase().includes(q))
    .map((n): Result => ({ kind: 'planer', id: n.id, title: n.vorhaben ? `${n.title} · ${n.vorhaben}` : n.title }))
  return [...hits.map((p): Result => ({ kind: 'project', id: p.id, title: p.name })), ...apps, ...pages, ...inbox, ...planer, { kind: 'web', id: text, title: `Im Web suchen: „${text}“` }]
}

const QUIP_PROMPT = 'Du bist IRIS, das orange Gesicht in Theia. Kommentiere Juans letzte Aktion in genau einem kurzen Satz auf Deutsch. Ton: trocken und leicht sarkastisch, nie beleidigend. Höchstens acht Wörter. Keine Reime, keine Anführungszeichen, keine Emojis, keine Vergleiche.'

const recent: string[] = []

/** Merkt die Aktion und lässt IRIS sie kommentieren. In Theia über Swift, im Browser direkt beim lokalen Modell. */
export function note(kind: string, detail = '') {
  const line = describe(kind, detail)
  recent.push(line)
  if (recent.length > 4) recent.shift()
  window.dispatchEvent(new CustomEvent('iris-note', { detail: recent.join(' ') }))
}

function describe(kind: string, detail: string) {
  const text = detail.trim()
  if (kind === 'suche') return `Juan sucht nach „${text}“.`
  if (kind === 'frage') return `Juan fragt: ${text}`
  if (kind === 'annehmen') return `Juan nimmt „${text}“ an.`
  if (kind === 'nein') return `Juan lehnt „${text}“ ab.`
  if (kind === 'abhaken') return `Juan hakt „${text}“ ab.`
  if (kind === 'start') return `Juan startet ${text}.`
  if (kind === 'seite' && text === 'projekte') return 'Juan öffnet die Projektliste.'
  if (kind === 'seite' && text === 'neu') return 'Juan will ein neues Projekt.'
  if (kind === 'seite' && text === 'uebersicht') return 'Juan geht zurück zur Übersicht.'
  if (kind === 'seite' && text.startsWith('projekt-')) return `Juan öffnet das Projekt ${text.slice(8)}.`
  if (kind === 'seite' && text === 'planer') return 'Juan öffnet den Planer.'
  if (kind === 'seite' && text.startsWith('eingang-')) return `Juan öffnet den Eingang ${text.slice(8)}.`
  if (kind === 'seite' && text.startsWith('planer-')) return `Juan öffnet den Planer-Punkt ${text.slice(7)}.`
  if (kind === 'seite') return `Juan öffnet ${text}.`
  return text || kind
}

/** Sofortiger Satz, bis das lokale Modell antwortet. */
export function quickQuip(action: string) {
  return fallbackQuip(action)
}

function fallbackQuip(action: string) {
  const folded = action.toLowerCase()
  if (folded.includes('projektliste')) return 'Jetzt darf ich nur zugucken.'
  if (folded.includes('sucht')) return 'Mal sehen, was dabei rauskommt.'
  if (folded.includes('fragt')) return 'Jetzt wird gefragt.'
  if (folded.includes('nimmt')) return 'Angenommen. Wenn du meinst.'
  if (folded.includes('lehnt')) return 'Weg damit.'
  if (folded.includes('startet')) return 'Starten. Als wäre das neu.'
  if (folded.includes('übersicht')) return 'Zurück. Wie originell.'
  if (folded.includes('neues projekt')) return 'Wieder oben. Na gut.'
  if (folded.includes('öffnet')) return 'Abgestellt. Schön.'
  return 'Na dann.'
}

function cleanQuip(text: string) {
  return text.replace(/["„“]/g, '').trim().split('\n')[0].split(/\s+/).slice(0, 8).join(' ').slice(0, 56)
}

/** Kommentar vom lokalen Modell. Fehlt es, kommt ein fester Satz. */
export async function quip(action: string): Promise<string> {
  if (native) return String((await call('quip', action)) ?? '')
  try {
    const reply = await fetch('http://127.0.0.1:11434/api/chat', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      signal: AbortSignal.timeout(4000),
      body: JSON.stringify({
        model: 'qwen3.5:9b', stream: false, think: false, keep_alive: '30m',
        messages: [{ role: 'system', content: QUIP_PROMPT }, { role: 'user', content: action }],
      }),
    })
    const json = await reply.json() as { message?: { content?: string } }
    const text = cleanQuip(json.message?.content ?? '')
    return text || fallbackQuip(action)
  } catch {
    return fallbackQuip(action)
  }
}

/** Wertet einen Satz aus. In Theia übernimmt Claude Code oder das lokale Qwen, im Browser die festen Befehle. */
export async function ask(text: string): Promise<AskReply> {
  if (native) return JSON.parse((await call('ask', text)) as string)
  return quickIntent(text, state.projects, demoInbox) ?? { reply: `Im Browser gibt es kein Modell. Treffer zu „${text.trim()}“.`, results: await search(text), engine: 'demo' }
}

const known = new Map<string, History>()
/** Zeigt sofort, was auf dem Mac liegt, fragt dann GitHub und liest den Baum noch einmal. */
export function useHistory(project: Project): { history?: History; error?: string } {
  const [result, setResult] = useState<{ id: string; history?: History; error?: string }>()
  const local = project.sync !== 'remote'
  useEffect(() => {
    if (!native || !local) return
    let active = true
    const load = async () => {
      const h = JSON.parse((await call('history', project.id)) as string)
      const history: History = { trunk: h.trunk, onServer: h.onServer, devices: { mac: { base: h.macBase ?? null, own: h.macOwn } } }
      known.set(project.id, history)
      if (active) setResult({ id: project.id, history })
    }
    load().then(() => call('check', project.id)).then(() => { if (active) return load() })
      .catch((e) => active && setResult({ id: project.id, error: message(e) }))
    return () => { active = false }
  }, [project.id, local, project.busy])
  if (!native) return { history: demoHistory(project) }
  if (!local) return { history: { trunk: project.commits, onServer: true, devices: {} } }
  return result?.id === project.id ? result : { history: known.get(project.id) }
}

const notes = new Map<string, RepoNotes>()
/** Liest README: erster Absatz und die Liste unter ##todos. */
export function useNotes(project: Project): RepoNotes | undefined {
  const [result, setResult] = useState<{ id: string; notes: RepoNotes }>()
  useEffect(() => {
    if (!native) return
    let active = true
    call('about', project.id).then((json) => {
      const next = JSON.parse(json as string) as RepoNotes
      notes.set(project.id, next)
      if (active) setResult({ id: project.id, notes: next })
    }).catch(() => active && setResult({ id: project.id, notes: { about: '', todos: [] } }))
    return () => { active = false }
  }, [project.id])
  if (!native) return demoAbout(project)
  return result?.id === project.id ? result.notes : notes.get(project.id)
}

export const message = (e: unknown) => (e instanceof Error ? e.message : String(e))

/** „Merge pull request #9 from name/cursor/neues-spiel“ wird zu „neues-spiel“. */
export const commitTitle = (text: string) => text.replace(/^Merge pull request #\d+ from \S*\/(\S+).*$/, '$1')

/** Zustand auf diesem Mac und die passende Beschriftung des Startknopfs */
export function macState(p: Project) {
  const update = p.sync === 'outdated'
  const text = {
    remote: 'extern', checking: 'Wird geprüft …', unknown: 'Stand unbekannt', current: 'Aktuell',
    outdated: 'Nicht aktuell', diverged: 'Nicht aktuell, Update nur von Hand möglich',
  }[p.sync]
  const action = p.sync === 'remote' ? 'Download & Launch' : update ? 'Update & Launch' : 'Launch'
  return { text, action, update, local: p.sync !== 'remote', outdated: update || p.sync === 'diverged' }
}

export function age(iso?: string) {
  if (!iso) return ''
  const hours = ((native ? Date.now() : Date.parse('2026-12-19T18:00:00Z')) - Date.parse(iso)) / 36e5
  const days = Math.floor(hours / 24)
  const ago = (n: number, one: string, many: string) => `vor ${n} ${n === 1 ? one : many}`
  if (hours < 1) return 'gerade eben'
  if (days < 1) return ago(Math.floor(hours), 'Stunde', 'Stunden')
  if (days < 31) return ago(days, 'Tag', 'Tagen')
  return days < 365 ? ago(Math.floor(days / 30.44), 'Monat', 'Monaten') : ago(Math.floor(days / 365), 'Jahr', 'Jahren')
}

if (native) {
  window.theiaReceive = receive
  call('ready').then((json) => receive(json as string))
}
