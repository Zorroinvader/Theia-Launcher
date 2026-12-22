import { macState, type Project } from '@/theia'

const GIT = 'var(--primary)', MAC = 'var(--mac)', PAST = 'color-mix(in oklch, var(--muted-foreground) 35%, transparent)'

/**
 * Der Git-Baum in klein, von links nach rechts: ein Ring für GitHub (orange), einer für den Mac (blau).
 * Er zeigt nur, ob beide gleichauf sind, nicht wie weit sie auseinanderliegen.
 */
export function SyncLine({ project }: { project: Project }) {
  const ring = (x: number, y: number, color: string, fill = 'var(--background)') => <circle cx={x} cy={y} r={6} stroke={color} strokeWidth={3.5} fill={fill} />
  const { sync } = project
  return (
    <svg role="img" aria-label={macState(project).text} width={132} height={40} className="shrink-0" fill="none" strokeWidth={3} strokeLinecap="round">
      <title>{macState(project).text}</title>
      {sync === 'outdated' ? (
        <>
          <path stroke={PAST} d="M4 20H62" /><path stroke={GIT} d="M62 20H122" />
          {ring(62, 20, MAC)}{ring(122, 20, GIT)}
        </>
      ) : sync === 'diverged' ? (
        <>
          <path stroke={PAST} d="M4 12H50" /><path stroke={GIT} d="M50 12H122" /><path stroke={MAC} d="M50 12C72 12 66 31 88 31H100" />
          {ring(100, 31, MAC)}{ring(122, 12, GIT)}
        </>
      ) : (
        <>
          <path stroke={PAST} d="M4 20H122" />
          {sync === 'current' ? ring(122, 20, GIT, MAC) : ring(122, 20, 'var(--muted-foreground)')}
        </>
      )}
    </svg>
  )
}
