import { Button } from '@/components/ui/button'
import { SyncLine } from '@/components/sync-line'
import { commitTitle, isDemo, launch, macState, message, note, type Project } from '@/theia'
import { cn } from '@/lib/utils'
import { href, projectRoute } from '@/route'
import { toast } from 'sonner'

export const start = (p: Project) => {
  const state = macState(p)
  if (isDemo) toast(state.action, { description: p.name })
  note('start', p.name)
  launch(p, 'standard', state.update).catch((e) => toast.error(message(e), { description: p.name }))
}

/** Der Link füllt die ganze Zeile, ein Knopf liegt darüber. */
export function RowLink({ project, className }: { project: Project; className?: string }) {
  return <a data-row href={href(projectRoute(project.id))} className={cn('min-w-0 flex-1 truncate outline-none after:absolute after:inset-0', className)}>{project.name}</a>
}

export const rowClass = 'group relative flex items-center scroll-my-12 rounded-md hover:bg-foreground/5 focus-within:bg-foreground/8'

/** Lokales Projekt mit Startknopf und kleinem Git-Verlauf. Auf der Übersicht steht darunter der letzte Commit. */
export function LocalProjectRow({ project, detail }: { project: Project; detail?: boolean }) {
  const last = project.commits[0] && commitTitle(project.commits[0].text)
  return (
    <li className={cn(rowClass, detail ? 'min-h-16 gap-6 px-4 py-2' : 'h-14 gap-6 px-4')}>
      <div className="min-w-0 flex-1">
        <RowLink project={project} className="type-body" />
        {detail && last && <p className="type-meta truncate">{last}</p>}
      </div>
      <Button size="sm" tabIndex={-1} disabled={project.busy} onClick={() => start(project)} className="relative z-10 opacity-0 group-focus-within:opacity-100 group-hover:opacity-100">
        {project.busy ? 'Lädt …' : macState(project).update ? 'Update & Launch' : 'Launch'}
      </Button>
      <SyncLine project={project} />
    </li>
  )
}
