import { Loader2Icon, SearchIcon } from 'lucide-react'
import { Tooltip, TooltipContent, TooltipTrigger } from '@/components/ui/tooltip'
import { looksLikeAsk } from '@/intent'
import { cn } from '@/lib/utils'
import { navigate } from '@/route'
import type { InboxLink, Result } from '@/theia'

const INBOX_LINK: Record<InboxLink, { color: string; label: string }> = {
  live: { color: 'bg-ok', label: 'Infos sind aktuell' },
  loading: { color: 'bg-brand', label: 'Infos werden geladen' },
  error: { color: 'bg-destructive', label: 'Keine Verbindung zu Gaia' },
}

/** Barcode-Wortmarke. Code 39 braucht * als Start und Stopp, sonst fehlt die lesbare Zeile. */
export function TheiaMark({ onClick, title }: { onClick: () => void; title?: boolean }) {
  return (
    <button type="button" onClick={onClick} aria-label="Theia" className={`type-mark transition-opacity duration-150 hover:opacity-70${title ? ' type-mark-title' : ''}`}>*THEIA*</button>
  )
}

/** Kleiner Punkt rechts neben der Suche: grün aktuell, Kreisel lädt, rot ohne Verbindung. */
function InboxLinkDot({ status, onRefresh }: { status: InboxLink; onRefresh: () => void }) {
  const { color, label } = INBOX_LINK[status]
  return (
    <Tooltip>
      <TooltipTrigger asChild>
        <button type="button" aria-label={`${label}. Infos neu laden`} onClick={onRefresh} disabled={status === 'loading'}
          className="flex size-6 shrink-0 items-center justify-center disabled:opacity-100">
          {status === 'loading'
            ? <Loader2Icon role="status" aria-label={label} className="size-3.5 animate-spin text-brand" />
            : <span role="status" className={cn('size-2 rounded-full', color)} />}
        </button>
      </TooltipTrigger>
      <TooltipContent side="bottom">{label}</TooltipContent>
    </Tooltip>
  )
}

/** Kopf auf jeder Seite: Theia, Suche, Stand der Infos. */
export function Header({ query, setQuery, inboxLink, onRefresh, searching, asking, results, selected, setSelected, pickResult, askQuery }: {
  query: string
  setQuery: (text: string) => void
  inboxLink: InboxLink
  onRefresh: () => void
  searching: boolean
  asking: boolean
  results: Result[]
  selected: number
  setSelected: (n: number) => void
  pickResult: (result: Result) => void
  askQuery: () => void
}) {
  const back = () => { setQuery(''); navigate('uebersicht') }
  return (
    <header className="absolute inset-x-0 top-0 z-10 flex items-center gap-3 px-8 pt-6 pb-4">
      <div className="w-36 shrink-0" aria-hidden />
      <button type="button" onClick={back} className="type-body shrink-0 px-1 text-foreground">Theia</button>
      <label className="search-field flex h-10 min-w-0 flex-1 items-center gap-2 rounded-lg px-3">
        <SearchIcon className="size-4 shrink-0 text-muted-foreground" />
        <input data-search autoFocus aria-label="Suchen oder fragen" value={query} placeholder="Suchen oder fragen"
          onChange={(e) => { setQuery(e.target.value); if (e.target.value.trim()) navigate('uebersicht') }}
          onKeyDown={(e) => {
            if (e.key === 'Enter') {
              e.preventDefault()
              if (searching && results[selected] && (selected > 0 || !looksLikeAsk(query))) { pickResult(results[selected]); return }
              askQuery()
              return
            }
            if (!searching) return
            if (e.key === 'ArrowDown') { e.preventDefault(); setSelected(Math.min(selected + 1, Math.max(results.length - 1, 0))) }
            if (e.key === 'ArrowUp') { e.preventDefault(); setSelected(Math.max(selected - 1, 0)) }
            if (e.key === 'Escape' && query) { e.preventDefault(); setQuery('') }
          }}
          className="type-body min-w-0 flex-1 bg-transparent text-left outline-none" />
      </label>
      <InboxLinkDot status={inboxLink} onRefresh={onRefresh} />
    </header>
  )
}
