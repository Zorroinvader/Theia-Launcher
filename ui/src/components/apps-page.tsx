import { useEffect, useState } from 'react'
import { toast } from 'sonner'
import { Input } from '@/components/ui/input'
import { isDemo, listApps, message, openResult, search, type Result } from '@/theia'
import { cn } from '@/lib/utils'
import { rowClass } from '@/components/project-row'

/** Apps finden und starten. Ohne Suchtext die ersten Einträge, sonst die Treffer der Theia-Suche. */
export function AppsPage() {
  const [text, setText] = useState('')
  const [apps, setApps] = useState<Result[]>([])
  useEffect(() => {
    let active = true
    const load = text.trim()
      ? search(text).then((r) => r.filter((x) => x.kind === 'app'))
      : listApps()
    load.then((r) => { if (active) setApps(r) }).catch((e) => toast.error(message(e)))
    return () => { active = false }
  }, [text])
  const open = (app: Result) => {
    if (isDemo) toast(app.title)
    openResult(app).catch((e) => toast.error(message(e)))
  }
  return (
    <div>
      <h1 className="type-title">Apps</h1>
      <Input aria-label="Apps suchen" value={text} onChange={(e) => setText(e.target.value)} placeholder="Apps suchen …" className="type-body mt-6 h-10 max-w-md" />
      {apps.length === 0 && <p className="type-meta mt-6">{text.trim() ? 'Keine App gefunden.' : 'Apps werden geladen …'}</p>}
      <ul className="-mx-4 mt-6">
        {apps.map((app) => (
          <li key={app.id} className={cn(rowClass, 'h-12 gap-3 px-4')}>
            {app.icon && <img src={app.icon} alt="" className="size-6" />}
            <button data-row className="type-body min-w-0 flex-1 truncate text-left outline-none after:absolute after:inset-0" onClick={() => open(app)}>{app.title}</button>
          </li>
        ))}
      </ul>
    </div>
  )
}
