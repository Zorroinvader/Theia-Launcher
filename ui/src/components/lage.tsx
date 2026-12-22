import { ChevronRightIcon } from 'lucide-react'
import { InboxAction, KIND_NAME, ProjectRow } from '@/components/home'
import { PlanerBlock } from '@/components/planer-page'
import { groupByVorhaben, inboxHeadline, vorhabenOf, type InboxItem, type Project } from '@/theia'
import { inboxRoute, navigate, planerRoute, themaRoute } from '@/route'

const DAYS = ['Sonntag', 'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag']
const MONTHS = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember']

/** Heutiges Datum als Sonntag, 20. Dezember. */
function todayLabel(now = new Date()) {
  return `${DAYS[now.getDay()]}, ${now.getDate()}. ${MONTHS[now.getMonth()]}`
}

function isoToday(now = new Date()) {
  const m = String(now.getMonth() + 1).padStart(2, '0')
  const d = String(now.getDate()).padStart(2, '0')
  return `${now.getFullYear()}-${m}-${d}`
}

/** Was heute oben steht: der Termin von heute, sonst der letzte Gedanke. */
function lageLead(planer: InboxItem[]) {
  const today = isoToday()
  return planer.find((item) => item.start === today)
    ?? planer.find((item) => item.kind === 'idee' || item.kind === 'vorschlag')
    ?? planer[0]
}

function topicOf(item: InboxItem) {
  return vorhabenOf(item) || (item.kind && KIND_NAME[item.kind] ? KIND_NAME[item.kind] : '')
}

function openItem(item: InboxItem) {
  const topic = vorhabenOf(item)
  navigate(topic ? themaRoute(topic) : inboxRoute(item.id))
}

/** Zeile mit Pfeil rechts: die Seite geht weiter. */
function NextRow({ title, kind, onClick }: { title: string; kind?: string; onClick: () => void }) {
  return (
    <button type="button" onClick={onClick}
      className="flex w-full items-center gap-3 rounded-lg px-3 py-2.5 text-left outline-none transition-colors duration-150 hover:bg-[#2b2b2b]/50 focus-visible:bg-[#2b2b2b]/50">
      <span className="type-body min-w-0 flex-1 truncate">{title}</span>
      {kind && <span className="type-meta shrink-0">{kind}</span>}
      <ChevronRightIcon className="size-5 shrink-0 text-muted-foreground" aria-hidden />
    </button>
  )
}

/** Abschnittszeile mit Pfeil rechts, damit man immer zur Liste kommt. */
function SectionLink({ title, onClick }: { title: string; onClick: () => void }) {
  return (
    <button type="button" onClick={onClick}
      className="mt-8 flex min-h-6 w-full items-center gap-3 rounded-lg px-3 py-2 text-left outline-none transition-colors duration-150 hover:bg-[#2b2b2b]/50 focus-visible:bg-[#2b2b2b]/50">
      <span className="type-heading min-w-0 flex-1">{title}</span>
      <ChevronRightIcon className="size-5 shrink-0 text-muted-foreground" aria-hidden />
    </button>
  )
}

/** Alle Oberkategorien aus Eingang und Planer, mit kurzer Zeile darunter. */
export function themenOf(inbox: InboxItem[], planer: InboxItem[]) {
  const names: string[] = []
  const seen = new Set<string>()
  for (const item of [...planer, ...inbox]) {
    const name = vorhabenOf(item)
    if (!name || seen.has(name)) continue
    seen.add(name)
    names.push(name)
  }
  return names.map((name) => {
    const open = inbox.filter((item) => vorhabenOf(item) === name)
    const kept = planer.filter((item) => vorhabenOf(item) === name)
    const bits = [...kept, ...open].slice(0, 3).map((item) => item.title)
    if (open.length) bits.push(`${open.length} neu`)
    return { name, meta: bits.join(' · '), open: open.length }
  })
}

/** Starthub: heute, die nächsten Themen, die Projekte. */
export function LagePage({ inbox, planer, projects, loading }: {
  inbox: InboxItem[]
  planer: InboxItem[]
  projects: Project[]
  loading: boolean
}) {
  const lead = lageLead(planer)
  const next = inbox.slice(0, 3)
  // Ohne neue Eingänge bleiben die letzten Themen sichtbar, damit der Weg dorthin nicht leer ist.
  const lastThemen = next.length === 0 ? themenOf([], planer).slice(0, 3) : []
  const lastLoose = next.length === 0 && lastThemen.length === 0 ? planer.filter((item) => !vorhabenOf(item)).slice(0, 3) : []
  const local = projects.filter((p) => p.sync !== 'remote').slice(0, 2)
  return (
    <div className="w-full">
      <p className="type-meta">Heute</p>
      {lead ? <h1 className="type-title mt-2">{lead.title}</h1> : <h1 className="type-title mt-2">Theia</h1>}
      <p className="type-meta mt-2">{todayLabel()}</p>

      <SectionLink title="Aktuelle Themen" onClick={() => navigate('themen')} />
      {next.length === 0 && lastThemen.length === 0 && lastLoose.length === 0 && <p className="type-meta mt-2 px-3">Nichts Neues.</p>}
      <ul className="mt-2">
        {next.map((item) => (
          <li key={item.id}>
            <NextRow title={inboxHeadline(item)} kind={topicOf(item)} onClick={() => openItem(item)} />
          </li>
        ))}
        {lastThemen.map((topic) => (
          <li key={topic.name}>
            <NextRow title={topic.name} onClick={() => navigate(themaRoute(topic.name))} />
          </li>
        ))}
        {lastLoose.map((item) => (
          <li key={item.id}>
            <NextRow title={inboxHeadline(item)} kind={topicOf(item)} onClick={() => navigate(planerRoute(item.id))} />
          </li>
        ))}
      </ul>

      <SectionLink title="Projekte" onClick={() => navigate('projekte')} />
      {loading && projects.length === 0 && <p className="type-meta mt-2">Projekte werden geladen …</p>}
      <ul className="mt-2">
        {local.map((project) => (
          <li key={project.id}><ProjectRow project={project} compact /></li>
        ))}
      </ul>
    </div>
  )
}

/** Liste der Oberkategorien. Ein Klick öffnet das Thema. */
export function ThemenPage({ inbox, planer }: { inbox: InboxItem[]; planer: InboxItem[] }) {
  const themen = themenOf(inbox, planer)
  const loose = groupByVorhaben(inbox).loose
  // Ohne neue Eingänge bleiben die letzten losen Punkte aus dem Planer in der Liste.
  const lastLoose = inbox.length === 0 ? groupByVorhaben(planer).loose : []
  return (
    <div className="w-full">
      <h1 className="type-title">Aktuelle Themen</h1>
      {themen.length === 0 && loose.length === 0 && lastLoose.length === 0 && <p className="type-meta mt-6">Gerade nichts offen.</p>}
      <ul className="mt-4">
        {themen.map((topic) => (
          <li key={topic.name}>
            <button type="button" onClick={() => navigate(themaRoute(topic.name))}
              className="flex w-full items-center gap-3 rounded-lg px-3 py-2 text-left outline-none transition-colors duration-150 hover:bg-[#2b2b2b]/50 focus-visible:bg-[#2b2b2b]/50">
              <span className="min-w-0 flex-1">
                <span className="type-heading block">{topic.name}</span>
                {topic.meta && <span className="type-meta mt-1 block truncate">{topic.meta}</span>}
              </span>
              <ChevronRightIcon className="size-5 shrink-0 text-muted-foreground" aria-hidden />
            </button>
          </li>
        ))}
        {loose.map((item) => (
          <li key={item.id}>
            <NextRow title={inboxHeadline(item)} kind={topicOf(item)} onClick={() => navigate(inboxRoute(item.id))} />
          </li>
        ))}
        {lastLoose.map((item) => (
          <li key={item.id}>
            <NextRow title={inboxHeadline(item)} kind={topicOf(item)} onClick={() => navigate(planerRoute(item.id))} />
          </li>
        ))}
      </ul>
    </div>
  )
}

/** Ein Thema: was schon gilt, darunter neue Punkte zum Bestätigen. */
export function ThemaPage({ name, inbox, planer, onInbox, onDone }: {
  name: string
  inbox: InboxItem[]
  planer: InboxItem[]
  onInbox: (item: InboxItem, state: 'accepted' | 'rejected') => void
  onDone: (item: InboxItem) => void
}) {
  const kept = planer.filter((item) => vorhabenOf(item) === name)
  const open = inbox.filter((item) => vorhabenOf(item) === name)
  return (
    <div className="w-full">
      <h1 className="type-title">{name}</h1>
      {kept.length > 0 && (
        <section className="mt-8">
          <h2 className="type-heading mb-3">Bestehend</h2>
          <PlanerBlock items={kept} onDone={onDone} lead />
        </section>
      )}
      {open.length > 0 && (
        <section className="mt-8">
          <h2 className="type-heading mb-3">Neu</h2>
          <ul className="grid gap-2">
            {open.map((item) => (
              <li key={item.id} className="flex flex-wrap items-center gap-3 rounded-lg bg-[#2b2b2b]/45 px-3 py-3">
                <button type="button" onClick={() => navigate(inboxRoute(item.id))} className="min-w-0 flex-1 text-left">
                  <span className="type-body block">{item.title}</span>
                  <span className="type-meta mt-1 block">{[item.kind && KIND_NAME[item.kind], item.text].filter(Boolean).join(' · ')}</span>
                </button>
                <span className="flex shrink-0 items-center gap-2">
                  <InboxAction item={item} onInbox={onInbox} compact />
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}
      {kept.length === 0 && open.length === 0 && <p className="type-meta mt-6">Hier ist gerade nichts offen.</p>}
    </div>
  )
}
