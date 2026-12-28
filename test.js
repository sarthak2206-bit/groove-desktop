const assert = require('node:assert/strict')
const select = require('./release.js')
const asset = {name:'Groove-0.10.0-arm64.zip',id:17,size:128,state:'uploaded',digest:'sha256:'+'a'.repeat(64)}
const sample = {draft:false,prerelease:false,tag_name:'v0.10.0',assets:[asset]}
assert.equal(select(sample,'0.9.9').id,17)
for(const version of ['0.10.0','1.0.0']) assert(select(sample,version).current)
for(const change of [{draft:true},{prerelease:true},{tag_name:'v0.10.0-beta'},{tag_name:'v1.2.3/evil'},{assets:[]},{assets:[asset,asset]}])
  assert.equal(select({...sample,...change},'0.1.0'),null)
for(const change of [{size:0},{size:50000001},{digest:'bad'},{id:-1},{name:'other.zip'}])
  assert.equal(select({...sample,assets:[{...asset,...change}]},'0.1.0'),null)
console.log('14 release fixtures passed')
const vm=require('node:vm')
const js=require('node:fs').readFileSync('Groove.html','utf8').split('<script>')[1].split('</script>')[0]
const classes=new Set(), nodes={}
const ctx=new Proxy({createImageData:()=>({data:{set(){}}})},{get:(obj,k)=>obj[k]||(()=>{})})
const node=()=>({style:{},getContext:()=>ctx})
ctx.canvas={toDataURL:()=>'cover'}
const document={getElementById:id=>nodes[id]??=node(),createElement:node,body:{classList:{toggle:(k,on)=>on?classes.add(k):classes.delete(k),contains:k=>classes.has(k)}}}
const env={document,location:{hash:''}}
vm.runInNewContext(js,env)
assert(classes.has('on'))
nodes.play.onclick()
assert(!classes.has('on'))
nodes.scene.onclick()
assert(classes.has('night'))
env.update('<demo>','Artist','Player',true,'data:image/jpeg;base64,ab')
assert.equal(nodes.title.textContent,'<demo>')
assert.equal(nodes.label.style.backgroundImage,nodes.sleeve.style.backgroundImage)
assert(classes.has('on'))
env.suspend(true)
assert.equal(nodes.spin.style.animationPlayState,'paused')
env.backdrop('test')
assert(classes.has('custom'))
nodes.photo.onclick()
assert(!classes.has('custom'))
console.log('Scene state tests passed')
