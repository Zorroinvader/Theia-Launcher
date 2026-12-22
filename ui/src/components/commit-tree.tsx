import { useState } from 'react'
import { Button } from '@/components/ui/button'
import { cn } from '@/lib/utils'
import { age, commitTitle, type Commit, type Device, type History } from '@/theia'

type Place = Device | 'git'
type Row = Commit & { lane: number; base?: number; device?: Device; places: Place[] }

const PLACES = {
  git: { label: 'GitHub', color: 'var(--primary)' },
  mac: { label: 'Mac', color: 'var(--mac)' },
  win: { label: 'Windows-PC', color: 'var(--win)' },
}
const ROW = 50
const FEW = 7
const laneX = (lane: number) => 14 + lane * 30

const isMerge = (text: string) => text.startsWith('Merge ')

/** GitHub ist der Stamm, eigene Commits eines Geräts zweigen nach rechts ab. */
function layout(history: History) {
  const rows: Row[] = history.trunk.map((c, i) => ({ ...c, lane: 0, base: i, places: i || !history.onServer ? [] : ['git'] }))
  const branches: { device: Device; lane: number; first: Row; anchor?: Row }[] = []
  for (const device of ['mac', 'win'] as const) {
    const state = history.devices[device]
    const anchor = state && rows.find((r) => r.base === state.base)
    if (!state) continue
    if (!state.own.length) { anchor?.places.push(device); continue }
    const lane = branches.length + 1
    const own = state.own.map((c, i): Row => ({ ...c, lane, device, places: i ? [] : [device] }))
    // Nach Datum einsortieren, aber immer über dem Commit, von dem sie abzweigen
    for (const row of own) {
      const at = rows.findIndex((r) => r === anchor || (r.lane === 0 && Date.parse(r.date) < Date.parse(row.date)))
      const after = rows.findLastIndex((r) => r.device === device) + 1      // Reihenfolge der eigenen Commits behalten
      rows.splice(Math.max(at < 0 ? rows.length : at, after), 0, row)
    }
    branches.push({ device, lane, first: own[0], anchor })
  }
  return { rows, branches }
}

export function CommitTree({ history }: { history: History }) {
  const [all, setAll] = useState(false)
  // Gekürzt wird nur unterhalb der Stelle, an der das letzte Gerät steht.
  const needed = Math.max(FEW, ...Object.values(history.devices).map((d) => (d.base ?? 0) + 1))
  const cutOff = !all && history.trunk.length > needed
  const { rows, branches } = layout(cutOff ? { ...history, trunk: history.trunk.slice(0, needed) } : history)
  const y = (row: Row) => rows.indexOf(row) * ROW + ROW / 2
  const trunk = rows.filter((r) => r.lane === 0)
  const width = laneX(branches.length) + 14
  const bottom = y(trunk[trunk.length - 1])
  // Was GitHub dem Mac voraus hat, ist orange. Genau diesen Teil holt ein Update.
  const mac = history.devices.mac
  const macRow = mac && trunk.find((r) => r.base === mac.base)
  const missing = mac && (mac.base ?? 1) > 0
  const isMissing = (r: Row) => missing && r.lane === 0 && (!macRow || r.base! < macRow.base!)
  const seen = new Set<string>()

  return (
    <div className="relative">
      <svg aria-hidden width={width} height={rows.length * ROW} className="absolute top-0 left-0" fill="none" strokeWidth={3} strokeLinecap="round">
        <path className="stroke-muted-foreground/35" d={`M${laneX(0)} ${y(trunk[0])}V${cutOff ? rows.length * ROW : bottom}`} />
        {missing && <path stroke={PLACES.git.color} d={`M${laneX(0)} ${y(trunk[0])}V${macRow ? y(macRow) : bottom}`} />}
        {branches.map((b) => {
          const x = laneX(b.lane), color = PLACES[b.device].color
          // Zweigt er weiter unten ab, als die Liste reicht, läuft die Linie unten hinaus.
          if (!b.anchor) return <path key={b.device} stroke={color} d={`M${x} ${y(b.first)}V${rows.length * ROW}`} />
          const end = y(b.anchor)
          return <path key={b.device} stroke={color} d={`M${x} ${y(b.first)}V${end - 44}C${x} ${end - 12} ${laneX(0)} ${end - 34} ${laneX(0)} ${end}`} />
        })}
        {rows.map((r, i) => {
          const color = r.device ? PLACES[r.device].color : isMissing(r) || r.places.includes('git') ? PLACES.git.color : r.places[0] ? PLACES[r.places[0]].color : 'var(--muted-foreground)'
          // Hier steht ein Gerät: großer Ring. Sonst ein einfacher Punkt.
          return r.places.length
            ? <circle key={i} cx={laneX(r.lane)} cy={y(r)} r={8} stroke={color} strokeWidth={4}
                // Stehen mehrere am selben Commit, füllt der zweite die Mitte.
                fill={r.places[1] ? PLACES[r.places[1]].color : 'var(--background)'} />
            : <circle key={i} cx={laneX(r.lane)} cy={y(r)} r={5} fill={color} stroke="var(--background)" strokeWidth={3} />
        })}
      </svg>
      <ol>
        {rows.map((r, i) => {
          // Das Alter steht nur da, wo es sich ändert.
          const when = age(r.date), repeated = seen.has(when)
          seen.add(when)
          return (
            <li key={i} className="type-body flex items-center gap-4" style={{ height: ROW, paddingLeft: width + 10 }}>
              <p className={cn('min-w-0 truncate', isMerge(r.text) && 'text-muted-foreground')} title={r.sha ? `${r.text} (${r.sha.slice(0, 7)})` : r.text}>
                {commitTitle(r.text)}{r.device && <span className="sr-only">, nur auf {PLACES[r.device].label}</span>}
              </p>
              {r.places.map((place) => <span key={place} className="type-body shrink-0" style={{ color: place === 'git' ? 'var(--brand)' : PLACES[place].color }}>{PLACES[place].label}</span>)}
              <span className={cn('type-meta ml-auto shrink-0', repeated && 'sr-only')}>{when}</span>
            </li>
          )
        })}
      </ol>
      {cutOff && <Button variant="ghost" size="sm" className="mt-1 text-muted-foreground" style={{ marginLeft: width }} onClick={() => setAll(true)}>Ältere anzeigen</Button>}
    </div>
  )
}
