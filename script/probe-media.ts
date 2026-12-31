import {spawn,spawnSync,execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {createReadStream,existsSync,mkdirSync,readFileSync,statSync,writeFileSync} from 'node:fs';
import {basename,join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {setTimeout as wait} from 'node:timers/promises';

type Method={class:string,scope:string,selector:string,encoding:string};
type Movie={pid:string,title:string,asset:string,duration:number};
type Snapshot={schema:number,libraryLoaded:boolean,queryAvailable:boolean,methods:Method[],movies:Movie[],
  files:{sha256:string,path:string}[],errors:string[],receipts:{id:string,source?:{sha256:string}}[],
  sha256:string,original:string,device:string,time:string,related:string};

async function digest(path:string) {
  const hash=createHash('sha256');
  for await (const data of createReadStream(path)) hash.update(data);
  return hash.digest('hex');
}

export function summarize(s:Snapshot) {
  if(s.schema!==1 || !s.sha256 || !Array.isArray(s.movies)) throw Error('快照无效');
  const ids=s.receipts.filter(r=>r.source?.sha256===s.sha256).map(r=>r.id);
  const title=s.original.replace(/\.[^.]+$/,'');
  return {
    time:s.time,queryAvailable:s.queryAvailable,libraryLoaded:s.libraryLoaded,errors:s.errors,
    paths:s.files.filter(f=>f.sha256===s.sha256).map(f=>f.path),
    candidates:s.movies.filter(m=>ids.includes(m.pid)||m.title===title).map(m=>({...m,
      evidence:ids.includes(m.pid)?'历史入库编号':'仅标题相同'})),
    related:s.related,classes:new Set(s.methods.map(m=>m.class)).size,
    // Selector names are leads only. Never call an unknown method.
    imports:s.methods.filter(m=>/import|insert.*(track|asset|item)|add.*(file|video|movie|asset)/i.test(m.selector)),
    storage:s.methods.filter(m=>/(assign|allocat|generat|creat|destination|managed).*(path|url|location|file)/i.test(m.selector))
  };
}

export function compare(a:Snapshot,b:Snapshot,copy?:{sha256:string,name:string}) {
  if(!a.device||a.device!==b.device||a.sha256!==b.sha256) throw Error('需要同一设备、同一原片的快照');
  const before=summarize(a),after=summarize(b);
  const same=copy?.sha256===a.sha256;
  const changes=a.queryAvailable && b.queryAvailable ? {
    added:b.movies.filter(m=>!a.movies.some(old=>old.pid===m.pid)),
    removed:a.movies.filter(m=>!b.movies.some(now=>now.pid===m.pid)),
    renamed:a.movies.flatMap(old=>{const now=b.movies.find(m=>m.pid===old.pid);
      return now&&old.title!==now.title?[{pid:old.pid,from:old.title,to:now.title}]:[];})
  }:null;
  return {before,after,changes,reverse:!copy?null:{sameBytes:same,name:copy.name,
    originalName:same&&copy.name===a.original,
    matchesPreviousPath:same&&before.paths.some(p=>basename(p)===copy.name)},
    relatedRemoved:a.related==='yes'&&b.related==='no'?true:null};
}

async function capture(size:number) {
  if(process.platform!=='win32'||!Number.isSafeInteger(size)||size<=0) throw Error('请在 Windows 指定有效原片');
  const tools=process.env.LIBIMOBILEDEVICE_DIR||join(process.env.LOCALAPPDATA!,'Programs','libimobiledevice.1.2.1-r1122-win-x64');
  const bin=(name:string)=>join(tools,name+'.exe');
  const ids=execFileSync(bin('idevice_id'),['-l'],{encoding:'utf8'}).trim().split(/\s+/).filter(Boolean);
  if(ids.length!==1||!/^[a-z0-9-]+$/i.test(ids[0])) throw Error('请只连接一台已信任的 iPad');
  const port='49228';
  const proxy=spawn(bin('iproxy'),[port,'22',ids[0]],{stdio:'ignore'});
  try {
    await new Promise<void>((ok,bad)=>{proxy.once('spawn',ok);proxy.once('error',bad);});
    await wait(650);
    if(proxy.exitCode!==null) throw Error('USB 转发失败');
    const r=spawnSync('ssh.exe',['-T','-p',port,'-o','HostKeyAlgorithms=+ssh-rsa','-o','HostKeyAlias=ipad-'+ids[0],
      '-o','ConnectTimeout=10','root@127.0.0.1',"su mobile -c '/usr/local/bin/airtransfer7d --inspect-media "+size+"'"],
      {encoding:'utf8',stdio:['inherit','pipe','inherit'],maxBuffer:64*1024*1024,timeout:300000});
    if(r.error||r.status!==0) throw r.error||Error('设备取样失败，请核对新版 DEB 及 SSH');
    const data=JSON.parse(r.stdout);
    return {...data,device:createHash('sha256').update(ids[0]).digest('hex')};
  } finally {proxy.kill();}
}

async function main() {
  const [mode,x,y,z]=process.argv.slice(2);
  const root=resolve('state','media-probe');
  mkdirSync(root,{recursive:true});
  const file=(label:string)=>{
    if(!/^[a-z0-9_-]{1,48}$/i.test(label||'')) throw Error('请输入英文或数字快照名');
    return join(root,label+'.json');
  };
  if(mode==='capture'&&x&&y) {
    if(existsSync(file(x))) throw Error('快照已存在，请使用新名称');
    const sha256=await digest(y);
    const s:Snapshot={...await capture(statSync(y).size),sha256,original:basename(y),
      time:new Date().toISOString(),related:['yes','no'].includes(z)?z:'unknown'};
    const summary=summarize(s);
    writeFileSync(file(x),JSON.stringify(s,null,2),{flag:'wx'});
    console.log(file(x),summary.classes,'classes',summary.paths,summary.errors);
  } else if(mode==='compare'&&x&&y&&x!==y) {
    const read=(label:string)=>JSON.parse(readFileSync(file(label),'utf8'));
    const report=compare(read(x),read(y),z?{name:basename(z),sha256:await digest(z)}:undefined);
    const out=join(root,x+'-to-'+y+'.report.json');
    writeFileSync(out,JSON.stringify(report,null,2));
    console.log(out,report.before.paths,report.after.paths,report.reverse);
  } else throw Error('capture <标签> <原片路径> [yes|no] 或 compare <前> <后> [回传文件路径]');
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href) main().catch(e=>{console.error(e.message);process.exitCode=1;});
