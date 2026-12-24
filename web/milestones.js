const milestones = [...document.querySelectorAll('[data-goal]')];
const count = document.querySelector('#count');
const summary = document.querySelector('#summary');
const progress = document.querySelector('progress');
const track = document.querySelector('.track');
const spokenCount = document.querySelector('#spoken-count');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
const retry = document.querySelector('.counter button');
const format = new Intl.NumberFormat('en-GB').format;

let frame;
function showProgress(accounts, goal) {
  const animate = !spokenCount.textContent && accounts > 0 && !reducedMotion.matches;
  spokenCount.textContent = format(accounts);
  cancelAnimationFrame(frame);
  const start = performance.now();
  function tick(now) {
    const elapsed = Math.max(0, now - start);
    const fraction = animate && !reducedMotion.matches ? Math.min(elapsed / 1400, 1) : 1;
    const value = Math.floor(accounts * (1 - (1 - fraction) ** 3));
    count.textContent = format(value);
    if (goal) track.style.setProperty('--filled', `${100 * value / goal}%`);
    if (fraction < 1) frame = requestAnimationFrame(tick);
  }
  tick(start);
}

function render(accounts) {
  const next = milestones.find(item => Number(item.dataset.goal) > accounts);
  for (const item of milestones) {
    const reached = accounts >= Number(item.dataset.goal);
    item.dataset.state = reached ? 'reached' : item === next ? 'next' : 'future';
    item.querySelector('span').textContent = reached ? '✓ Goal reached' : item === next ? 'Up next' : 'Locked';
  }

  const goal = next ? Number(next.dataset.goal) : null;
  track.hidden = !next;
  showProgress(accounts, goal);
  if (next) {
    progress.max = goal;
    progress.value = accounts;
    // Keep 100% for completed goals, even when only one account remains.
    const percent = Math.floor(accounts * 1000 / goal) / 10;
    summary.textContent = `${percent}% towards the next unlock`;
  } else {
    summary.textContent = '100% · We’ve reached every goal!';
  }
}

let refreshing = false;
async function refresh() {
  if (refreshing) return;
  refreshing = true;
  retry.hidden = true;
  if (count.textContent === '—') summary.textContent = 'Checking the account count…';
  try {
    const response = await fetch('https://appview.craftsky.social/v1/public/stats', {
      credentials: 'omit',
      signal: AbortSignal.timeout(10000),
    });
    if (!response.ok) throw new Error();
    const { accounts } = await response.json();
    if (!Number.isSafeInteger(accounts) || accounts < 0) throw new Error();
    render(accounts);
  } catch {
    summary.textContent = count.textContent === '—'
      ? 'We couldn’t load the account count.'
      : 'Showing the last count. We couldn’t refresh it.';
    retry.hidden = false;
  } finally {
    refreshing = false;
  }
}

retry.addEventListener('click', refresh);
refresh();
setInterval(() => {
  if (!document.hidden) refresh();
}, 60000);
