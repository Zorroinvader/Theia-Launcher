import type { InboxItem, Project, Result } from '@/theia'

export type AskReply = {
  reply: string
  navigate?: string
  filter?: string
  results?: Result[]
  reload?: boolean
  engine?: string
}

const fold = (text: string) => text.toLowerCase()
  .replaceAll('ö', 'oe').replaceAll('ä', 'ae').replaceAll('ü', 'ue').replaceAll('ß', 'ss')

const KINDS: [string, string, string][] = [
  ['aufgabe', 'Aufgaben', 'aufgab'],
  ['idee', 'Ideen', 'idee'],
  ['termin', 'Termine', 'termin'],
  ['notiz', 'Notizen', 'notiz'],
  ['vorschlag', 'Vorschläge von Claude', 'vorschlag'],
]

/** true, wenn die Eingabe eher ein Satz oder Befehl ist als ein App- oder Projektname. */
export function looksLikeAsk(text: string) {
  const q = fold(text.trim())
  if (!q) return false
  if (q.includes(' ')) return true
  return /^(oeffne|offne|zeig|zeige|starte|launch|filter|nur|open|show|lade|aktualis)/.test(q)
    || ['projekte', 'planer', 'eingang', 'themen', 'aufgaben', 'ideen', 'termine', 'notizen', 'apps', 'archiv', 'reload', 'refresh', 'wochenplan'].includes(q)
    || /neu laden|aktualis|alles aktuell|reload|refresh/.test(q)
}

/** Feste Befehle, damit „öffne die Projekte“ ohne Modell sofort geht. */
export function quickIntent(text: string, projects: Project[], inbox: InboxItem[]): AskReply | null {
  const raw = text.trim()
  const q = fold(raw)
  if (!q) return null
  if (q.includes('neu laden') || q.includes('reload') || q.includes('refresh') || q.includes('neu einlesen') || (q.includes('lade') && q.includes('neu'))) {
    return { reply: 'Alles neu geladen', reload: true, engine: 'rules' }
  }
  if (q.includes('aktualis') || q.includes('alles aktuell')) {
    const project = projects.find((p) => q.includes(p.name.toLowerCase()))
    return { reply: project ? `${project.name} ist aktuell` : 'Projekte aktualisiert', reload: true, navigate: project ? `projekt-${project.id}` : undefined, engine: 'rules' }
  }
  const kind = KINDS.find(([, , key]) => q.includes(key) || q.includes(key + 'n'))
  if (kind && (q.includes('nur') || q.includes('filter') || q.includes('zeig') || q.includes('oeffne') || q === kind[0] || q === fold(kind[1]))) {
    const items = inbox.filter((item) => (item.kind ?? '') === kind[0] || fold(item.from).includes(kind[0]))
    return {
      reply: kind[1],
      navigate: 'uebersicht',
      filter: kind[0],
      results: items.map((item) => ({ kind: 'inbox', id: item.id, title: item.title })),
      engine: 'rules',
    }
  }
  if (q.includes('projekt') && !q.includes('neu') && (q.includes('oeffne') || q.includes('zeig') || q === 'projekte')) {
    return { reply: 'Projekte', navigate: 'projekte', engine: 'rules' }
  }
  if (q.includes('eingang') || q === 'inbox' || q.includes('themen') || q.includes('aktuelle')) return { reply: 'Aktuelle Themen', navigate: 'themen', filter: '', engine: 'rules' }
  if (q === 'apps' || (q.includes('apps') && (q.includes('oeffne') || q.includes('zeig')))) return { reply: 'Apps', navigate: 'apps', engine: 'rules' }
  if (q.includes('planer') || q.includes('gedank') || q.includes('erinner') || (q.includes('offen') && (q.includes('zeig') || q.includes('was')))) {
    return { reply: 'Aktuelle Themen', navigate: 'themen', engine: 'rules' }
  }
  if (q.includes('archiv')) return { reply: 'Archiv', navigate: 'archiv', engine: 'rules' }
  if (q.includes('neu') && q.includes('projekt')) return { reply: 'Neues Projekt', navigate: 'neu', engine: 'rules' }
  const start = raw.match(/^(?:starte|launch|öffne|oeffne|open)\s+(.+)$/i)
  if (start) {
    const name = start[1].trim().toLowerCase()
    const project = projects.find((p) => p.name.toLowerCase() === name || p.id.toLowerCase() === name)
      ?? projects.find((p) => p.name.toLowerCase().includes(name))
    if (project) {
      const launch = /^(starte|launch)\b/i.test(raw)
      return { reply: project.name, navigate: launch ? undefined : `projekt-${project.id}`, engine: 'rules' }
    }
  }
  if (q.includes('todo')) {
    const project = projects.find((p) => q.includes(p.name.toLowerCase()))
    if (project) return { reply: `Todos von ${project.name}`, navigate: `projekt-${project.id}`, engine: 'rules' }
  }
  return null
}

export const KIND_LABEL: Record<string, string> = {
  aufgabe: 'Aufgaben', idee: 'Ideen', termin: 'Termine', notiz: 'Notizen', vorschlag: 'Vorschläge von Claude',
}
