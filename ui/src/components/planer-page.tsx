import { CheckIcon } from 'lucide-react'
import { InboxTags, KIND_NAME } from '@/components/home'
import { groupByVorhaben, inboxContext, inboxHeadline, vorhabenOf, type InboxItem } from '@/theia'
import { navigate, planerRoute } from '@/route'

const DAYS = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag']
const MONTHS = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember']

const KIND_MEANING: Record<string, string> = {
  termin: 'Ein angenommener Termin.',
  idee: 'Ein offener Gedanke.',
  aufgabe: 'Eine offene Aufgabe.',
  notiz: 'Eine angenommene Notiz.',
  vorschlag: 'Ein gemerkter Vorschlag von Claude.',
}

/** ISO-Tag als Date in lokaler Zeit, sonst nichts. */
function parseDay(value?: string) {
  const parts = value?.split('-').map(Number) ?? []
  if (parts.length !== 3 || parts.some((n) => !n)) return null
  return new Date(parts[0], parts[1] - 1, parts[2])
}

function dayLabel(value: string) {
  const date = parseDay(value)
  if (!date) return value
  return `${DAYS[(date.getDay() + 6) % 7]}, ${date.getDate()}. ${MONTHS[date.getMonth()]}`
}

/** Gedanken, Aufgaben und Erinnerungen einer Fläche, gemischt aus allen Arten. */
export function PlanerBlock({ items, onDone, lead }: {
  items: InboxItem[]; onDone: (item: InboxItem) => void; lead?: boolean
}) {
  const thoughts = items.filter((item) => item.kind === 'idee' || item.kind === 'vorschlag')
  const tasks = items.filter((item) => item.kind === 'aufgabe')
  const notes = items.filter((item) => item.kind === 'notiz')
  const dates = items.filter((item) => item.kind === 'termin')
    .sort((a, b) => (a.start || '').localeCompare(b.start || ''))
  return (
    <>
      {thoughts.length > 0 && (
        <section className="planer-thoughts" aria-label="Letzte Gedanken">
          {thoughts.map((item, i) => (
            <button key={item.id} type="button" onClick={() => navigate(planerRoute(item.id))}
              className={[
                'planer-thought',
                lead && i === 0 ? 'planer-thought-lead' : '',
                item.kind === 'vorschlag' ? 'planer-thought-vorschlag' : '',
              ].filter(Boolean).join(' ')}>
              {item.title}
            </button>
          ))}
        </section>
      )}

      {tasks.length > 0 && (
        <section className="planer-tasks" aria-label="Zum Abhaken">
          {tasks.map((item) => (
            <div key={item.id} className="planer-task">
              <button type="button" className="planer-check" aria-label={`Abhaken: ${item.title}`}
                onClick={() => onDone(item)}>
                <CheckIcon className="size-4" />
              </button>
              <button type="button" className="planer-task-title" onClick={() => navigate(planerRoute(item.id))}>
                {item.title}
              </button>
            </div>
          ))}
        </section>
      )}

      {(notes.length > 0 || dates.length > 0) && (
        <section className="planer-remember" aria-label="Erinnerungen">
          {notes.map((item) => (
            <button key={item.id} type="button" className="planer-note" onClick={() => navigate(planerRoute(item.id))}>
              {item.title}
            </button>
          ))}
          {dates.map((item) => (
            <button key={item.id} type="button" className="planer-date" onClick={() => navigate(planerRoute(item.id))}>
              {inboxHeadline(item)}
            </button>
          ))}
        </section>
      )}
    </>
  )
}

/** Fläche für den Moment ohne Aufgabe: Oberkategorien zuerst, darin Ideen, Termine und der Rest. */
export function PlanerPage({ items, loading, onDone }: {
  items: InboxItem[]; loading: boolean; onDone: (item: InboxItem) => void
}) {
  const { groups, loose } = groupByVorhaben(items)
  return (
    <div className="planer-field">
      <h1 className="type-title">Planer</h1>
      {loading && items.length === 0 && <p className="type-meta mt-6">Planer wird geladen …</p>}
      {!loading && items.length === 0 && <p className="type-meta mt-6">Gerade nichts offen.</p>}

      {groups.map((group) => (
        <section key={group.name} className="planer-vorhaben" aria-label={group.name}>
          <h2 className="type-heading">{group.name}</h2>
          <PlanerBlock items={group.items} onDone={onDone} />
        </section>
      ))}

      {loose.length > 0 && (
        <section className="planer-vorhaben" aria-label="Weitere">
          {groups.length > 0 && <h2 className="type-heading">Weitere</h2>}
          <PlanerBlock items={loose} onDone={onDone} lead={groups.length === 0} />
        </section>
      )}
    </div>
  )
}

/** Angenommener Punkt: Titel, Bedeutung, Infos und Herkunft. Aufgaben lassen sich hier abhaken. */
export function PlanerDetail({ item, onDone }: { item: InboxItem; onDone: (item: InboxItem) => void }) {
  const kind = item.kind && KIND_NAME[item.kind] ? item.kind : ''
  const text = inboxContext(item)
  const category = vorhabenOf(item)
  const fromDate = item.from.match(/\d{4}-\d{2}-\d{2}/)?.[0]
  const source = item.from.replace(/^[^·]+·\s*/, '').replace(/,?\s*\d{4}-\d{2}-\d{2}\s*$/, '').trim() || item.from
  const when = item.start ? (item.end && item.end !== item.start ? `${dayLabel(item.start)} – ${dayLabel(item.end)}` : dayLabel(item.start)) : ''
  const meaning = item.kind === 'termin' && item.from.includes('Kalender')
    ? 'Ein Termin im Kalender.'
    : (kind ? KIND_MEANING[kind] : 'Ein angenommener Punkt.')
  return (
    <div>
      <header className="flex items-start justify-between gap-4">
        <div>
          <h3 className="type-heading break-words">{inboxHeadline(item)}</h3>
          <InboxTags item={item} />
        </div>
        {item.kind === 'aufgabe' && (
          <button type="button" className="planer-check mt-1" aria-label={`Abhaken: ${item.title}`}
            onClick={() => onDone(item)}>
            <CheckIcon className="size-4" />
          </button>
        )}
      </header>
      {category && (
        <section className="mt-8 max-w-[65ch]">
          <h4 className="type-section mb-2">Gehört zu</h4>
          <p className="type-body">{category}</p>
        </section>
      )}
      <section className="mt-8 max-w-[65ch]">
        <h4 className="type-section mb-2">Was es ist</h4>
        <p className="type-body">{meaning}</p>
      </section>
      <section className="mt-8 max-w-[65ch]">
        <h4 className="type-section mb-2">Infos</h4>
        <p className="type-body">{text || 'Keine weitere Beschreibung.'}</p>
        {when && <p className="type-meta mt-2">{when}</p>}
      </section>
      <section className="mt-8 max-w-[65ch]">
        <h4 className="type-section mb-2">Woher es kommt</h4>
        <p className="type-body">{source}</p>
        {fromDate && <p className="type-meta mt-2">{dayLabel(fromDate)}</p>}
      </section>
    </div>
  )
}
