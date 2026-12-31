import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';

// A launch audits all retained imports. Use the last result per token in each captured log.
export function compareVideoAudits(before:string, after:string) {
  function parse(log:string) {
    const rows = new Map<string,{id:string,status:string}>();
    for (const m of log.matchAll(/Movie audit token=(\S+) persistentID=(\d+) .* status=([a-z-]+)\s*$/gm)) {
      rows.set(m[1], {id:m[2],status:m[3]});
    }
    return rows;
  }
  const baseline=parse(before), current=parse(after);
  if (!baseline.size) throw new Error('同步前日志缺少 Movie audit 记录');
  return Array.from(baseline, ([token, prior]) => {
    const next=current.get(token);
    const result = prior.status !== 'unchanged' ? 'invalid-baseline' : !next ? 'missing-audit'
      : next.id !== prior.id ? 'id-changed' : next.status;
    return {token, id:prior.id, result};
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [a,b]=process.argv.slice(2);
  if (!a || !b || a===b) throw new Error('node script/check-video-sync.ts before.log after.log');
  const rows=compareVideoAudits(readFileSync(a,'utf8'),readFileSync(b,'utf8'));
  console.table(rows);
  if (rows.some(row=>row.result!=='unchanged')) process.exitCode=1;
}
