import subprocess as sp,sys,os,time
from pathlib import Path
if Path.cwd().parts[-2:] != ('build', 'gallery'):
    sys.exit('Run only inside the disposable build/gallery copy.')
if sys.argv[1]=='prepare':
    app=Path('EnjoyMusic/EnjoyMusicApp.swift')
    s=app.read_text()
    i=s.index('                    if screen.hasSuffix("-wide"), let scene')
    j=s.index('                }\n        }\n    }\n}',i)
    s=s[:i]+'''                    try? await Task.sleep(for: .milliseconds(600))
                    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
                          let win = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first else { return }
                    let width: CGFloat = screen == "home-small" ? 800 : 1320
                    let size = CGSize(width: width, height: width == 800 ? 650 : 960)
                    scene.sizeRestrictions?.minimumSize = size
                    scene.sizeRestrictions?.maximumSize = size
                    try? await Task.sleep(for: .milliseconds(screen == "login-server" ? 3000 : 2100))
                    let mode = UIAccessibility.isReduceTransparencyEnabled ? "reduce" : "standard"
                    let modePath = ProcessInfo.processInfo.environment["CAPTURE_OUT"]! + ".mode"
                    try? mode.write(toFile: modePath, atomically: true, encoding: .utf8)
                    let fmt = UIGraphicsImageRendererFormat()
                    fmt.scale = 1
                    let image = UIGraphicsImageRenderer(bounds: win.bounds, format: fmt).image { canvas in
                        for part in scene.windows where !part.isHidden && part.alpha > 0 {
                            let area = part.convert(part.bounds, to: win)
                            part.drawHierarchy(in: area, afterScreenUpdates: true)
                        }
                    }
                    let target = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CAPTURE_OUT"]!)
                    try? image.jpegData(compressionQuality: 0.91)?.write(to:target,options:.atomic)
''' + s[j:]
    s=s.replace('"queue", "quality-dark"', '"devices", "queue", "quality-dark"')
    s=s.replace('account.recent = screen.hasPrefix("recommend") ? [] : Array(GalleryProtocol.tracks.dropFirst())','account.recent = screen.hasPrefix("recommend") ? [] : (GalleryProtocol.charts.charts.first?.tracks ?? GalleryProtocol.tracks)')
    s=s.replace('if screen.hasPrefix("login") { return }','account.settings.accentColor = "blue"\n        if screen.hasPrefix("login") { return }')
    s=s.replace('case "/api/account/listening":','''case "/api/account/devices":
            data = Data(#"[{"id":"example","kind":"iPhone","playing":true,"current":false,"online":true,"trackKey":"demo/0","title":"风停以前","positionMs":83000}]"#.utf8)
            type = "application/json"
        case "/api/account/listening":''')
    s=s.replace('account.settings.playerAppearance = screen', '''account.library.playlists = [
            UserPlaylist(id: "day", name: "清晨散步", tracks: Array(GalleryProtocol.tracks.dropFirst(2))),
            UserPlaylist(id: "night", name: "夜晚的公路", tracks: Array(GalleryProtocol.tracks.dropFirst()))
        ]
        account.settings.playerAppearance = screen''')
    s=s.replace('if screen.hasPrefix("home") && screen.hasSuffix("-wide") {', 'if ["home", "home-small", "home-inspector"].contains(screen) {')
    s=s.replace('let first = screen == "home-wide" ?', 'let first = !screen.contains("long") ?')
    login=Path("EnjoyMusic/Views/LoginView.swift")
    login.write_text(login.read_text().replace("private struct ServerSettingsView","struct ServerSettingsView"))
    s=s.replace('if screen.hasPrefix("launch") {', """if screen == "queue-panel" {
                    PlayerQueueSheet {}
                } else if screen == "devices-panel" {
                    PlayerDevicesSheet()
                } else if screen == "more-panel" {
                    PlayerMoreSheet(track: GalleryProtocol.tracks[0], onAddToPlaylist: { _ in }, onNavigateCollection: { _ in }, onClose: {})
                } else if screen == "server-panel" {
                    ServerSettingsView(cover: nil) {}
                } else if screen == "quality-panel" {
                    PlayerQualitySheet {}
                } else if screen.hasPrefix("launch") {""")
    s=s.replace('.dynamicTypeSize(screen', '.environment(account).environment(player).dynamicTypeSize(screen')
    s=s.replace('let size = CGSize(width: width,', 'let size = screen.hasSuffix("-panel") ? CGSize(width: 590, height: 700) : CGSize(width: width,')
    app.write_text(s)
    main=Path('EnjoyMusic/Views/MainTabView.swift')
    main.write_text(main.read_text().replace('private var listMode = false','private var listMode = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "library-light"'))
    main.write_text(main.read_text().replace("@State private var queueOpen = false", '@State private var queueOpen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "home-inspector"').replace('#if DEBUG && targetEnvironment(simulator)', '#if DEBUG'))
    player=Path('EnjoyMusic/Views/PlayerView.swift')
    player.write_text(player.read_text().replace('if scene == "queue" { panel = .queue }','if scene == "queue" { panel = .queue }\n            if scene == "devices" { panel = .devices }'))
    settings=Path("EnjoyMusic/Views/SettingsView.swift")
    settings.write_text(settings.read_text()
        .replace('managingAccount = screen == "settings-account"', 'managingAccount = true')
        .replace('.defaultScrollAnchor(ProcessInfo.processInfo.environment["GALLERY_SCREEN"]?.hasPrefix("settings-bottom") == true ? .bottom : .top)', '.defaultScrollAnchor(.top)')
        .replace("@State private var section = 0", '@State private var section = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "settings-bottom" ? 2 : 0'))
    sys.exit()
exe=Path('DerivedData/Build/Products/Debug-maccatalyst/EnjoyMusic.app/Contents/MacOS/EnjoyMusic').resolve()
screen_dir=Path('screens').resolve()
for case in 'home explore search-many home-small home-dark library-light settings home-inspector report'.split():
    out=screen_dir/(case+'.jpg')
    env=dict(os.environ,GALLERY_SCREEN=case,CAPTURE_OUT=str(out))
    with open('gallery-output','w') as log:
        p=sp.Popen([exe,'-AppleLanguages','(zh-Hans)','-AppleLocale','zh_CN'],env=env,stdout=log,stderr=log)
        for attempt in range(145):
            if out.exists() or p.poll()!=None:break
            time.sleep(.1)
        if p.poll()==None:
            p.terminate()
            try:p.wait(timeout=2)
            except sp.TimeoutExpired:p.kill();p.wait()
    if not out.exists():
        sp.run(["open","-n","--env","GALLERY_SCREEN="+case,"--env","CAPTURE_OUT="+str(out),str(exe.parents[2])])
        for attempt in range(90):
            if out.exists(): break
            time.sleep(.15)
        if os.environ.get("GITHUB_ACTIONS") == "true":
            sp.run(["pkill","-x","EnjoyMusic"])
    if not out.exists():
        print(case,'failed',p.returncode,Path('gallery-output').read_text()[-900:],flush=True)
        if case=='home':sys.exit(1)
        continue
    modeFile=Path(str(out)+'.mode')
    print(case,len(out.read_bytes()),modeFile.read_text() if modeFile.exists() else "unknown",flush=True)
    import base64
    data=base64.b64encode(out.read_bytes()).decode()
    for i in range(0,len(data),5000): print('MACSHOT',case,i,data[i:i+5000])
