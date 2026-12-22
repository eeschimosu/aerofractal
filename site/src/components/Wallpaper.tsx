/**
 * The desktop picture: one rectangle split again and again, each piece set deeper than the last, with sun from the
 * top left. Colours come from the --wp-* tokens, so it follows the theme.
 */
interface Pane {
  x: number;
  y: number;
  w: number;
  h: number;
}

const W = 1600;
const H = 1000;
const GOLDEN = 0.618;

function nestedPanes(count: number): Pane[] {
  const panes: Pane[] = [];
  let pane: Pane = { x: 0, y: 0, w: W, h: H };
  for (let i = 0; i < count; i += 1) {
    const margin = 44 * 0.7 ** i;
    const keep = { ...pane };
    // Keep the larger share: right, then bottom, then left, then top
    if (i % 4 === 0) keep.x += pane.w * (1 - GOLDEN);
    if (i % 4 === 1) keep.y += pane.h * (1 - GOLDEN);
    if (i % 2 === 0) keep.w *= GOLDEN;
    else keep.h *= GOLDEN;
    pane = { x: keep.x + margin, y: keep.y + margin, w: keep.w - margin * 2, h: keep.h - margin * 2 };
    panes.push(pane);
  }
  return panes;
}

const PANES = nestedPanes(5);

export default function Wallpaper() {
  return (
    <svg className="wallpaper" viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <rect width={W} height={H} style={{ fill: 'var(--wp-0)' }} />
      {PANES.map((p, i) => {
        const cast = 80 * 0.62 ** i;
        const fill = i === PANES.length - 1 ? 'var(--wp-sun)' : `var(--wp-${i + 1})`;
        return (
          <g key={fill}>
            <rect x={p.x} y={p.y} width={p.w} height={p.h} style={{ fill }} />
            {/* The top and left edges throw a hard shadow onto the deeper plane */}
            <path
              d={`M${p.x} ${p.y}h${p.w}v${cast}H${p.x + cast}V${p.y + p.h}H${p.x}Z`}
              style={{ fill: 'var(--wp-shadow)' }}
            />
            {/* The far edges catch the light */}
            <path
              d={`M${p.x + p.w} ${p.y}V${p.y + p.h}H${p.x}`}
              fill="none"
              strokeWidth={2}
              style={{ stroke: 'var(--wp-lip)' }}
            />
          </g>
        );
      })}
    </svg>
  );
}
