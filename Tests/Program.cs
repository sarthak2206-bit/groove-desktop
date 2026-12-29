using System.Text.Json;
using var doc=JsonDocument.Parse(File.ReadAllBytes("selected.json"));
var item=doc.RootElement;
var bytes=File.ReadAllBytes("approved.zip");
var count=0;
var enabled=false;
var root=Path.GetFullPath("test-data");
Task<(string? path,bool fresh)> Run()=>Stage.Save(item,root,()=>enabled,id=>{count++;return Task.FromResult(bytes);});
if((await Run()).path!=null||count!=0)throw new Exception("opt out");
enabled=true;
try{
    await Stage.Save(item,root,()=>enabled,id=>throw new IOException());
    throw new Exception("failure swallowed");
}catch(IOException){}
bytes[99]^=1;
try{
    await Stage.Save(item,root,()=>enabled,id=>Task.FromResult(bytes));
    throw new Exception("tamper accepted");
}catch(InvalidDataException){}
bytes[99]^=1;
var first=await Run();
var second=await Run();
if(!first.fresh||second.fresh||first.path!=second.path||count!=1)throw new Exception("deduplication");
Console.WriteLine("Windows 0.1.1 → 0.1.2 opted out=0, opted in=1, recheck=0 extra downloads. Transport failure and bad digest rejected.");
File.WriteAllBytes(first.path!,new byte[]{0});
var repair=await Run();
if(count!=2||!repair.fresh||!File.ReadAllBytes(first.path!).SequenceEqual(bytes))throw new Exception("repair");
Console.WriteLine("Windows revalidated cache and repaired corrupted ZIP.");