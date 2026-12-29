using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

internal static class Stage {
    internal static bool Valid(byte[] b,int size,string hash) =>
        b.Length==size && b.Length>=4 && b[0]==80 && b[1]==75 && b[2]==3 && b[3]==4 &&
        Convert.ToHexString(SHA256.HashData(b)).ToLowerInvariant()==hash;
    internal static async Task<(string? path,bool fresh)> Save(JsonElement item,string root,Func<bool> consent,Func<long,Task<byte[]>> fetch){
        if(!consent())return (null,false);
        var name=item.GetProperty("file").GetString()!;
        var digest=item.GetProperty("digest").GetString()!;
        var size=item.GetProperty("size").GetInt32();
        var id=item.GetProperty("id").GetInt64();
        if(!Regex.IsMatch(name,@"\AGroove-\d+\.\d+\.\d+-win-x64\.zip\z")||
           !Regex.IsMatch(digest,@"\A[0-9a-f]{64}\z")||id<=0||size is <=0 or >150000000)throw new InvalidDataException();
        var dir=Directory.CreateDirectory(Path.Combine(root,digest));
        if(dir.Attributes.HasFlag(FileAttributes.ReparsePoint))throw new InvalidDataException();
        var path=Path.Combine(dir.FullName,name);
        if(File.Exists(path)){
            if(File.GetAttributes(path).HasFlag(FileAttributes.ReparsePoint))throw new InvalidDataException();
            if(Valid(await File.ReadAllBytesAsync(path),size,digest))return (path,false);
            File.Move(path,Path.Combine(dir.FullName,"damaged-"+Guid.NewGuid()));
        }
        var bytes=await fetch(id);
        if(!Valid(bytes,size,digest))throw new InvalidDataException();
        if(!consent())return (null,false);
        var temp=Path.Combine(dir.FullName,Guid.NewGuid()+".part");
        try{
            await using(var output=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None,81920,true))
                await output.WriteAsync(bytes);
            if(!Valid(await File.ReadAllBytesAsync(temp),size,digest))throw new InvalidDataException();
            if(!consent())return (null,false);
            File.Move(temp,path);
            return (path,true);
        }finally{if(File.Exists(temp))File.Delete(temp);}
    }
}