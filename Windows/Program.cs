using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Windows.Media.Control;
using Windows.Storage.Streams;
using Session = Windows.Media.Control.GlobalSystemMediaTransportControlsSession;
using Manager = Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager;

static class Program {
    [STAThread] static void Main(string[] args) {
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.Run(new Groove(args.Contains("--smoke")));
    }
}

sealed class Groove : Form {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string? title);
    [DllImport("user32.dll",SetLastError=true)] static extern IntPtr SetParent(IntPtr child,IntPtr parent);
    [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr child);
    [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr parent,ref Point point);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h,int index);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h,int index,int value);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,int flags);
    [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    static IntPtr Worker() {
        var shell=GetShellWindow();
        if(shell==0)return 0;
        GetWindowThreadProcessId(shell,out var explorer);
        var icons=FindWindowEx(shell,0,"SHELLDLL_DefView",null);
        // Raised desktop icons use a layered sibling. Position directly below that sibling.
        if(icons!=0 && (GetWindowLong(icons,-20)&0x80000)!=0)return shell;
        IntPtr top=0;
        foreach(string name in new[]{"Progman","WorkerW"}) {
            top=0;
            while((top=FindWindowEx(0,top,name,null))!=0) {
                if(FindWindowEx(top,0,"SHELLDLL_DefView",null)==0) continue;
                var host=FindWindowEx(top,0,"WorkerW",null);
                if(host==0) host=FindWindowEx(0,top,"WorkerW",null);
                GetWindowThreadProcessId(host,out var pid);
                if(pid==explorer && host!=0 && FindWindowEx(host,0,"SHELLDLL_DefView",null)==0) return host;
            }
        }
        return 0;
    }
    readonly WebView2 web=new(){Dock=DockStyle.Fill};
    readonly NotifyIcon tray=new(){Text="Groove",Icon=SystemIcons.Application};
    readonly System.Windows.Forms.Timer timer=new(){Interval=1000};
    readonly string root=AppContext.BaseDirectory;
    readonly string data=Path.Combine(Environment.GetEnvironmentVariable("GROOVE_DATA")??Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Groove");
    Manager? manager;
    Screen display=Screen.PrimaryScreen!;
    bool live, busy, dark, desktop, spinning=true;
    int normalStyle;
    readonly int[] shift={0,0};
    string last="";
    double time;
    static string J(object? x)=>JsonSerializer.Serialize(x);
    Task<string> Run(string script)=>web.ExecuteScriptAsync(script);
    Session? Spotify()=>manager?.GetSessions().FirstOrDefault(s=>s.SourceAppUserModelId.EndsWith("Spotify.exe",StringComparison.OrdinalIgnoreCase)||s.SourceAppUserModelId.StartsWith("SpotifyAB.SpotifyMusic_",StringComparison.OrdinalIgnoreCase));
    public Groove(bool smoke) {
        Text="Groove";
        Width=1040; Height=680;
        StartPosition=FormStartPosition.CenterScreen;
        if(smoke){Opacity=0;ShowInTaskbar=false;}
        Controls.Add(web);
        Shown+=async (_,_)=>{
            try {
                Directory.CreateDirectory(data);
                var env=await CoreWebView2Environment.CreateAsync(null,Path.Combine(data,"WebView"));
                await web.EnsureCoreWebView2Async(env);
                var core=web.CoreWebView2;
                core.Settings.AreDefaultContextMenusEnabled=false;
                core.Settings.AreDevToolsEnabled=false;
                core.Settings.IsWebMessageEnabled=false;
                core.Settings.IsStatusBarEnabled=false;
                var url=new Uri(Path.Combine(root,"Groove.html")).AbsoluteUri+"#native";
                core.NavigationStarting+=(_,e)=>e.Cancel=e.Uri!=url;
                core.NewWindowRequested+=(_,e)=>e.Handled=true;
                var loaded=new TaskCompletionSource<bool>();
                core.NavigationCompleted+=(_,e)=>loaded.TrySetResult(e.IsSuccess);
                core.Navigate(url);
                if(!await loaded.Task.WaitAsync(TimeSpan.FromSeconds(20))) throw new Exception("Scene unavailable.");
                await Run(File.ReadAllText(Path.Combine(root,"release.js")));
                if(smoke){
                    manager=await Manager.RequestAsync();
                    var result=await Run("demo(false);night(true);importLRC('[00:01.00]Test');project(1);[document.body.className,$('projection').textContent,typeof selectRelease]");
                    File.WriteAllText(Path.Combine(data,"smoke.txt"),$"Rendered {result} | Spotify session {Spotify()!=null} | Desktop host {Worker()!=0} | Displays {Screen.AllScreens.Length}");
                    Close(); return;
                }
                MenuSetup();
                timer.Tick+=async (_,_)=>await Poll();
                timer.Start();
                if(File.Exists(Path.Combine(data,"stage-daily-v1"))) _=Check(false);
            } catch(Exception e) {
                if(smoke) File.WriteAllText(Path.Combine(data,"smoke.txt"),e.Message);
                else MessageBox.Show(e.Message,"Groove");
                Close();
            }
        };
        FormClosed+=(_,_)=>{timer.Stop();tray.Dispose();};
    }
    void MenuSetup(){
        var menu=new ContextMenuStrip();
        void Add(string title,Action action)=>menu.Items.Add(title,null,(_,_)=>action());
        Add("Spotify",async ()=>{ live=true;last="";await Poll(); });
        Add("Silent study",()=>{live=false;_=Run("demo(true)");spinning=true;});
        Add("Pause / resume study",()=>{if(!live){spinning=!spinning;_=Run($"demo({J(spinning)})");}});
        Add("My room · choose original portrait…",()=>Choose(false,true));
        Add("Return to studio",()=>_=Run("setRoom('')"));
        Add("Day / night",()=>{dark=!dark;_=Run($"night({J(dark)})");Aim(0);});
        Add("Load timed lyrics…",()=>Choose(true));
        Add("Projection up",()=>Aim(-5));
        Add("Projection down",()=>Aim(5));
        Add("Background…",()=>Choose(false));
        Add("Reset background",()=>_=Run("backdrop('')"));
        foreach(var s in Screen.AllScreens) Add("Display · "+s.DeviceName,()=>{display=s;Place(desktop);});
        Add("Desktop / preview",()=>Place(!desktop));
        var daily=Path.Combine(data,"stage-daily-v1");
        var auto=new ToolStripMenuItem("Automatically check and download daily"){CheckOnClick=true,Checked=File.Exists(daily)};
        auto.Click+=(_,_)=>{if(auto.Checked){File.WriteAllText(daily,"on");_=Check(false);}else File.Delete(daily);};
        menu.Items.Add(auto);
        var clock=new System.Windows.Forms.Timer{Interval=86400000};
        clock.Tick+=(_,_)=>{if(auto.Checked)_=Check(false);};
        clock.Start(); FormClosed+=(_,_)=>clock.Dispose();
        Add("Show verified update…",async ()=>await Reveal());
        Add("Check for updates…",async ()=>await Check(true));
        Add("Quit Groove",Close);
        tray.ContextMenuStrip=menu;tray.Visible=true;
    }
    void Place(bool enable){
        if(enable){
            var host=Worker();
            if(host==0){MessageBox.Show("Explorer has no compatible background surface. Staying in preview.");return;}
            if(!desktop)normalStyle=GetWindowLong(Handle,-16);
            SetWindowLong(Handle,-16,(normalStyle&~unchecked((int)0x80CF0000))|0x40000000);
            SetParent(Handle,host);
            if(GetParent(Handle)!=host){SetWindowLong(Handle,-16,normalStyle);MessageBox.Show("Explorer declined desktop attachment.");return;}
            desktop=true;
            var rect=display.Bounds;var point=rect.Location;
            ScreenToClient(host,ref point);
            var below=FindWindowEx(host,0,"SHELLDLL_DefView",null);
            if(!SetWindowPos(Handle,below,point.X,point.Y,rect.Width,rect.Height,0x30)){
                Place(false);
                MessageBox.Show("Could not position the scene behind desktop icons.");
            }
        }else{
            if(desktop){SetParent(Handle,0);SetWindowLong(Handle,-16,normalStyle);desktop=false;}
            var r=display.WorkingArea;
            SetWindowPos(Handle,0,r.Left+r.Width/10,r.Top+r.Height/10,r.Width*8/10,r.Height*8/10,0x30);
        }
    }
    void Aim(int delta){
        int i=dark?1:0;
        shift[i]=Math.Clamp(shift[i]+delta,-26,26);
        _=Run($"position({(dark?53:47)},{48+shift[i]},{(dark?-7:7)})");
    }
    async void Choose(bool lyrics,bool room=false){
        using var file=new OpenFileDialog{Filter=room?"Room portrait|*.jpg;*.jpeg":lyrics?"Synced lyrics|*.lrc":"Image|*.jpg;*.jpeg;*.png"};
        var key=last;
        if(file.ShowDialog()!=DialogResult.OK||key!=last)return;
        try{
            if(new FileInfo(file.FileName).Length>(lyrics?500000:10000000)) throw new Exception("File too large.");
            if(room){
                using var image=Image.FromFile(file.FileName);
                if(image.Width!=1152 || image.Height!=2048)throw new Exception("Select the original 1152 × 2048 room JPEG.");
                await Run($"setRoom('data:image/jpeg;base64,{Convert.ToBase64String(File.ReadAllBytes(file.FileName))}')");
                Aim(0);
            }else if(lyrics)await Run($"importLRC({J(File.ReadAllText(file.FileName))});project({J(time)})");
            else await Run($"backdrop('data:image/{(file.FileName.EndsWith(".png",StringComparison.OrdinalIgnoreCase)?"png":"jpeg")};base64,{Convert.ToBase64String(File.ReadAllBytes(file.FileName))}')");
        }catch(Exception e){MessageBox.Show(e.Message);}
    }
    async Task Poll(){
        if(busy||!live||WindowState==FormWindowState.Minimized)return;
        busy=true;
        try{
            manager??=await Manager.RequestAsync();
            var session=Spotify();
            if(session==null){if(live&&last!="idle"){last="idle";await Run("update('Ready when you are','Play a track in Spotify','Spotify',false,'')");}return;}
            var media=await session.TryGetMediaPropertiesAsync();
            var timeline=session.GetTimelineProperties();
            bool on=session.GetPlaybackInfo().PlaybackStatus==GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
            time=timeline.Position.TotalSeconds+(on?Math.Max(0,(DateTimeOffset.UtcNow-timeline.LastUpdatedTime).TotalSeconds):0);
            var key=J(new {media.Title,media.Artist,media.AlbumTitle,on});
            if(last!=key){
                string cover="";
                if(media.Thumbnail!=null){
                    using var stream=await media.Thumbnail.OpenReadAsync();
                    if(stream.Size is >0 and <8000000){
                        using var read=new DataReader(stream);
                        var bytes=new byte[(int)stream.Size];
                        await read.LoadAsync((uint)bytes.Length);
                        read.ReadBytes(bytes);
                        cover="data:image/jpeg;base64,"+Convert.ToBase64String(bytes);
                    }
                }
                if(!live)return;
                await Run($"update({J(media.Title)},{J(media.Artist)},'Spotify',{J(on)},{J(cover)})");
                last=key;
            }
            if(live)await Run($"project({J(time)})");
        }catch{last="";if(live&&!IsDisposed)await Run("update('Source unavailable','','Spotify',false,'')");}
        finally{busy=false;}
    }
    bool checking;
    string? staged;
    async Task<byte[]> Fetch(string endpoint,bool binary=false){
        var source=await Command(new[]{"auth","status","--active","--hostname","github.com","--json","hosts","--jq",".hosts[\"github.com\"][] | select(.active) | .tokenSource"});
        if(System.Text.Encoding.UTF8.GetString(source).Trim()!="keyring")throw new UnauthorizedAccessException();
        var args=new List<string>{"api","--hostname","github.com","repos/sarthak2206-bit/groove-desktop/releases/"+endpoint};
        if(binary)args.AddRange(new[]{"-H","Accept: application/octet-stream"});
        return await Command(args);
    }
    async Task<byte[]> Command(IEnumerable<string> args){
        var gh=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"GitHub CLI","gh.exe");
        var info=new System.Diagnostics.ProcessStartInfo(gh){CreateNoWindow=true,UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardInput=true};
        foreach(var arg in args)info.ArgumentList.Add(arg);
        foreach(var key in new[]{"GH_TOKEN","GITHUB_TOKEN","GH_CONFIG_DIR","GH_HOST","GH_ENTERPRISE_TOKEN","GITHUB_ENTERPRISE_TOKEN"})info.Environment.Remove(key);
        info.Environment["GH_NO_UPDATE_NOTIFIER"]="1";
        info.Environment["GH_PROMPT_DISABLED"]="1";
        using var p=System.Diagnostics.Process.Start(info)!;
        p.StandardInput.Close();
        using var limit=new CancellationTokenSource(TimeSpan.FromMinutes(2));
        using var cancel=limit.Token.Register(()=>{try{if(!p.HasExited)p.Kill();}catch{}});
        using var buffer=new MemoryStream();
        await p.StandardOutput.BaseStream.CopyToAsync(buffer,limit.Token);
        await p.WaitForExitAsync(limit.Token);
        if(p.ExitCode!=0)throw new Exception();
        return buffer.ToArray();
    }
    bool EnabledAuto()=>File.Exists(Path.Combine(data,"stage-daily-v1"));
    async Task Reveal(){
        try {
            if(staged==null||!File.Exists(staged))throw new IOException();
            var path=staged;
            var folder=Directory.GetParent(path)!;
            var bytes=await File.ReadAllBytesAsync(path);
            if(!Stage.Valid(bytes,bytes.Length,folder.Name))throw new InvalidDataException();
            MessageBox.Show($"Verified {path}\nReview the private release. Quit Groove, extract the unsigned build to a fresh folder and launch it there. Keep the previous folder for rollback.");
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(folder.FullName){UseShellExecute=true});
        }catch{MessageBox.Show("No verified update is ready. Choose Check for updates to retry.");}
    }
    async Task Check(bool manual){
        if(checking||(!manual&&!EnabledAuto()))return;
        checking=true;
        try{
            var version=typeof(Groove).Assembly.GetName().Version!.ToString(3);
            using var release=JsonDocument.Parse(await Fetch("latest"));
            var raw=await Run($"selectRelease(JSON.parse({J(release.RootElement.GetRawText())}),{J(version)},'win-x64')");
            using var parsed=JsonDocument.Parse(raw);
            var item=parsed.RootElement;
            if(item.TryGetProperty("current",out _)){staged=null;if(manual)MessageBox.Show("Groove is up to date.");return;}
            var name=item.GetProperty("file").GetString()!;
            if(manual&&!EnabledAuto()&&MessageBox.Show($"Download and verify {name} for review?","Groove",MessageBoxButtons.YesNo)!=DialogResult.Yes)return;
            var result=await Stage.Save(item,Path.Combine(data,"Updates"),()=>manual||EnabledAuto(),id=>Fetch("assets/"+id,true));
            staged=result.path;
            if(staged!=null&&manual)await Reveal();
            else if(result.fresh)tray.ShowBalloonTip(5000,"Groove update downloaded",name+" · Show verified update to review.",ToolTipIcon.Info);
        }catch{staged=null;if(manual)MessageBox.Show("Check GitHub CLI sign-in via Credential Manager, repository access, verification and disk space. No installation occurred.");}
        finally{checking=false;}
    }
}