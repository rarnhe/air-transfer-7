import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compare,summarize} from '../script/probe-media.ts';

const pid='18234567890123456789';
const movie={pid,title:'假期',duration:42,asset:'ipod-library://example'};
const before={schema:1,device:'tablet',original:'假期.mp4',time:'a',related:'yes',sha256:'abc',
  movies:[movie],queryAvailable:true,libraryLoaded:true,errors:[],
  files:[{path:'/var/mobile/Media/Purchases/1234567890123456789.mp4',sha256:'abc'},{path:'/wrong',sha256:'xyz'}],
  receipts:[{id:pid,source:{sha256:'abc'}}],
  methods:['importMovie:','destinationURLForFile:','other'].map(selector=>({selector,class:'ML3Example',scope:'-',encoding:'v@:@'}))};
const after={...before,time:'b',related:'no',files:[{path:'/var/mobile/Media/iTunes_Control/Music/F00/ABCD.mp4',sha256:'abc'}],
  movies:[{...movie,title:'1234567890123456789'},{...movie,pid:'2'}]};
const home = {...movie, pid:'11259461532159958666', type:8192};
const withHome = compare(before,{...after,movies:[movie,home]});
assert.deepEqual(withHome.changes!.added.map(item=>item.pid),[home.pid]);
assert.equal(withHome.changes!.removed.length,0);
const r=compare(before,after,{name:'1234567890123456789.mp4',sha256:'abc'});
assert.equal(r.before.imports.length,1);
assert.equal(r.before.storage.length,1);
assert.equal(r.before.paths.length,1);
assert.equal(r.changes!.renamed[0].pid,pid);
assert.equal(r.changes!.added[0].pid,'2');
assert.equal(r.after.candidates[1].evidence,'仅标题相同');
assert.equal(r.reverse!.matchesPreviousPath,true);
assert.equal(r.reverse!.originalName,false);
assert.equal(r.relatedRemoved,true);
assert.equal(compare(before,{...after,queryAvailable:false,related:'unknown'}).changes,null);
assert.equal(compare(before,after,{name:'假期.mp4',sha256:'xyz'}).reverse!.originalName,false);
assert.throws(()=>compare(before,{...after,device:'other'}));
assert.throws(()=>compare(before,{...after,sha256:'xyz'}));
assert.throws(()=>summarize({...before,schema:0}));
const native=readFileSync('src/native/daemon/MediaProbe.h','utf8');
assert(!/sqlite3_|writeToFile|method_invoke|objc_msgSend|performSelector|O_RDWR|O_WRONLY/.test(native));
assert(native.includes('method_getTypeEncoding')&&native.includes('O_RDONLY|O_NOFOLLOW'));
console.log('Read-only video probe fixtures PASS: selector inventory, hash paths, 64-bit IDs, reverse filename, manual UI observation, missing query');
