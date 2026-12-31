// Run with Node from any directory. Rebuild the registry paths after moving the project.
import { execFileSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { writeWindowsRegistryFiles } from '../script/registry.ts';

const action = process.argv[2] ?? 'install';
if (process.platform !== 'win32' || !['install','uninstall','generate'].includes(action)) {
  throw new Error('请在 Windows 运行 node dist\\install-folder-share.ts [install|uninstall|generate]');
}
const dist = import.meta.dirname;
if (action !== 'uninstall' && !existsSync(join(dist, 'transfer_cscript.js'))) {
  throw new Error('缺少共享脚本，请先运行 npm run build');
}
await writeWindowsRegistryFiles(dirname(dist), dist);
if (action !== 'generate') {
  execFileSync(join(process.env.SystemRoot || 'C:\\Windows','System32','reg.exe'),
    ['import', join(dist, action + '-folder-share.reg')], {stdio:'inherit'});
  console.log(action === 'install' ? '已安装当前用户的共享菜单' : '已卸载共享菜单');
}
