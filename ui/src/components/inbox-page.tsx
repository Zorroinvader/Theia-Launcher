import { InboxAction, InboxTags, KIND_NAME } from '@/components/home'
import { dayLabel, inboxContext, inboxHeadline, vorhabenOf, type InboxItem } from '@/theia'

const KIND_MEANING: Record<string, string> = {
  termin: 'Ein Termin. Annehmen legt ihn in den Kalender.',
  idee: 'Eine Idee, die festgehalten werden soll.',
  aufgabe: 'Eine offene Aufgabe.',
  notiz: 'Eine Notiz.',
  vorschlag: 'Ein Vorschlag von Claude, nicht von dir.',
}

/** Titel und Annehmen oben. Darunter was der Punkt heißt, die Infos und woher er kommt. */
export function InboxDetail({ item, onInbox }: {
  item: InboxItem
  onInbox: (item: InboxItem, state: 'accepted' | 'rejected') => void
}) {
  const kind = item.kind && KIND_NAME[item.kind] ? item.kind : ''
  const text = inboxContext(item)
  const category = vorhabenOf(item)
  const fromDate = item.from.match(/\d{4}-\d{2}-\d{2}/)?.[0]
  const source = item.from.replace(/^[^·]+·\s*/, '').replace(/,?\s*\d{4}-\d{2}-\d{2}\s*$/, '').trim() || item.from
  const when = item.start ? (item.end && item.end !== item.start ? `${dayLabel(item.start)} – ${dayLabel(item.end)}` : dayLabel(item.start)) : ''
  return (
    <div>
      <header className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-4 gap-y-2">
        <h3 className="type-heading break-words">{inboxHeadline(item)}</h3>
        <InboxAction item={item} onInbox={onInbox} />
        <div className="min-w-0"><InboxTags item={item} className="mt-0" /></div>
      </header>
      {category && (
        <section className="mt-8 max-w-[65ch]">
          <h4 className="type-section mb-2">Gehört zu</h4>
          <p className="type-body">{category}</p>
        </section>
      )}
      <section className="mt-8 max-w-[65ch]">
        <h4 className="type-section mb-2">Was es ist</h4>
        <p className="type-body">{kind ? KIND_MEANING[kind] : 'Ein Punkt aus dem Eingang.'}</p>
        {item.action && <p className="type-meta mt-2">Annehmen: {item.action}</p>}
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
        {kind === 'vorschlag' && <p className="type-body mt-2">Das hat Claude vorgeschlagen. Du hast es nicht selbst eingebracht.</p>}
      </section>
    </div>
  )
}
