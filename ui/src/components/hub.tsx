import { LocalProjectRow, rowClass } from '@/components/project-row'
import { macState, type Project } from '@/theia'
import { cn } from '@/lib/utils'
import { href } from '@/route'

type InboxItem = { from: string; title: string; action: string }

/** Startseite: weiterarbeiten, Neues anlegen, Eingang und der Rest der Projekte. */
export function Hub({ projects, inbox, loading }: { projects: Project[]; inbox: InboxItem[]; loading: boolean }) {
  const local = projects.filter((p) => macState(p).local)
  const outdated = local.filter((p) => macState(p).outdated)
  const ready = local.filter((p) => !macState(p).outdated)
  const remote = projects.filter((p) => !macState(p).local)
  return (
    <div>
      <h1 className="text-3xl font-semibold tracking-tight">Übersicht</h1>
      {projects.length === 0 && <p className="mt-6 text-muted-foreground">{loading ? 'Projekte werden geladen …' : 'Keine Projekte gefunden.'}</p>}

      {outdated.length > 0 && (
        <>
          <h2 className="mt-9 mb-2 text-muted-foreground">Nicht aktuell</h2>
          <ul className="-mx-4">
            {outdated.map((p) => <LocalProjectRow key={p.id} project={p} detail />)}
          </ul>
        </>
      )}

      {ready.length > 0 && (
        <>
          <h2 className="mt-9 mb-2 text-muted-foreground">Auf diesem Mac</h2>
          <ul className="-mx-4">
            {ready.map((p) => <LocalProjectRow key={p.id} project={p} detail />)}
          </ul>
        </>
      )}

      <h2 className="mt-9 mb-2 text-muted-foreground">Anlegen</h2>
      <ul className="-mx-4">
        <li className={cn(rowClass, 'h-12 px-4')}>
          <a data-row href={href('neu')} className="min-w-0 flex-1 truncate text-lg font-medium outline-none after:absolute after:inset-0">Neues Projekt</a>
        </li>
      </ul>

      {inbox.length > 0 && (
        <>
          <h2 className="mt-9 mb-2 text-muted-foreground">Eingang</h2>
          <ul className="-mx-4">
            {inbox.slice(0, 3).map((n) => (
              <li key={n.title} className={cn(rowClass, 'h-12 px-4')}>
                <a data-row href={href('eingang')} className="min-w-0 flex-1 truncate outline-none after:absolute after:inset-0">{n.title}</a>
              </li>
            ))}
          </ul>
        </>
      )}

      {remote.length > 0 && (
        <p className="mt-9">
          <a href={href('projekte')} className="text-[15px] text-muted-foreground hover:text-foreground">Alle Projekte, auch die nur auf GitHub</a>
        </p>
      )}
    </div>
  )
}
