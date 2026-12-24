<!--
The Simplified Chinese release notes, translated from CHANGELOG.md with the same shape: each release adds its section
here too, with the same version heading and date, a summary line, and ### 新功能 and ### 修复 for New and Fixed. Keep
the issue links and the names of the people thanked as they are, and the words the app uses
(docs/i18n/glossaries/zh-Hans.md and Zigzag/Resources/Localizable.xcstrings). scripts/check-strings.py stops a release
whose section is missing here or has other points or issues than the English.
-->
# 更新日志

Zigzag 的每个版本，最新的在最上面。App 会显示你正在用的版本的发行说明，所有版本的发行说明都在
[zigzagbrowser.com/release-notes](https://zigzagbrowser.com/release-notes)。

## [Unreleased]

### 新功能
- 在网页链接上使用“查询”（按 Mac 触控板设置，用力点按或三指轻点），链接旁边就会出现它的网页预览。点按预览即可在标签页中打开。在“设置 › Zigzag Mini”中，“链接预览”可以改为在页面上的 Mini 或 Mini 窗口中显示，“点按预览时”可以让你直接在预览里操作网页。选择“关闭”则保留 Mac 自带的预览。感谢 [ghostflyby](https://github.com/ghostflyby)。 ([#1047](https://github.com/ZigaoWang/zigzag/pull/1047))
- “设置 › 边栏”新增“空间名称”，和以前一样默认打开：关闭后，标签页上方的空间名称会消失，标签页随之上移。这时右键点按边栏的空白处，就能隐藏已固定标签页或给它们排序。 ([#1051](https://github.com/ZigaoWang/zigzag/issues/1051))

### 更改
- 在页面内 Mini 的历史记录开头后退，现在会关闭这个 Mini，按住 ⇧ 点按链接打开的 Mini 也一样。后退按钮、它的快捷键和轻扫都可以。以前在这里后退没有任何反应。感谢 [ghostflyby](https://github.com/ghostflyby)。 ([#1047](https://github.com/ZigaoWang/zigzag/pull/1047))
- 设置里多了单独的“边栏”部分，原来在“外观”里的边栏设置都在这里；“外观”则分成窗口、地址栏和网站几组。所有设置都还在，也保持你原来的选择。 ([#1048](https://github.com/ZigaoWang/zigzag/issues/1048))
- 截图时拖选区域，工具栏会保持不动，松手后再平滑展开，露出“截图”按钮。以前一开始拖，它就会突然变宽。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 按住 ⇧ 固定页面时，询问固定到哪里的面板现在以带标签的“名称”栏开头，文件夹和新文件夹的名称在它下面对齐。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 添加空间规则时，规则覆盖的范围现在就写在“匹配”下面，按钮也从“存储”改成了“添加”。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在“设置 › 开发者”和“设置 › 翻译”里，现在点按小小的 × 就能把网站、语言、网页尺寸或服务器从列表中移除，和设置里的其他列表一样。以前每一行都是一个更大的“移除”按钮。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 设置里“⌘ 点按的链接放在来源标签页下”“网站下载文件前先询问”和“为这些网站保留 Cookie”下面的说明，现在直接说清楚每一项的作用。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在命令栏里输入时，结果中已经打开的标签页旁边会显示“切换到标签页”，和要新打开的页面一眼就能分清。标题较长时，也会用上短地址留下的空间。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 书签页面上的文件夹现在和设置里的各个部分样式一致，文件夹图标也和书签栏里的一样。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 登录栏下面的密码菜单里，最底下打开已存储密码的链接现在叫“管理密码”。以前它叫“密码”，和上面打开 Mac 自己列表的“密码…”几乎一样。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))

### 修复
- 点按从屏幕边缘拉出的边栏旁的页面后，把指针移开，页面收起时浏览器窗口会留在原处，不再跑到最前。 ([#1015](https://github.com/ZigaoWang/zigzag/issues/1015))
- 迷你播放器自己消失，或被你关闭、最小化时，在其他桌面或程序坞里的 Zigzag 窗口会留在那里，不再跟着冒出来。 ([#1033](https://github.com/ZigaoWang/zigzag/issues/1033))
- 很窄的 Zigzag Mini 工具栏上现在总会留出可以拖动窗口的空位，“在…中打开”也不会再被挤成空白按钮。放不下的按钮会收进工具栏末尾的 ⋯ 菜单。 ([#1045](https://github.com/ZigaoWang/zigzag/issues/1045))
- “在 Zigzag Mini 中打开区块”现在会带上所选部分在原页面里的背景，一出现就在正确的位置，调整窗口大小时也不再跳来跳去。 ([#1046](https://github.com/ZigaoWang/zigzag/issues/1046))
- 只有一个空间时，在边栏上左右轻扫不会再让它滑动。无论边栏是展开、折叠还是从屏幕边缘出现，都保持不动。 ([#1052](https://github.com/ZigaoWang/zigzag/issues/1052))
- 回到休眠的标签页时，会先显示清晰的网页画面，不再闪白，随后网页出现在你原来的位置，重新打开 Zigzag 后也一样。如果你在网页准备好之前滚动、点按或输入，它会停在你移到的位置。 ([#1044](https://github.com/ZigaoWang/zigzag/issues/1044))
- 在书签栏文件夹的菜单里用鼠标中键点按网页，现在会在当前标签页后面的新标签页中打开，和直接在书签栏上一样。文件夹里的文件夹和书签栏末尾的 » 菜单也是如此。 ([#1054](https://github.com/ZigaoWang/zigzag/issues/1054))
- 让标签页休眠的扩展（如 New Tab Suspender）现在可以用了：标签页会真正休眠，扩展也能知道哪些标签页在休眠、每个标签页上次是什么时候使用的。正在显示、播放声音、通话中或有你输入内容的标签页会保持唤醒。Firefox 扩展还可以随标签页保存设置，New Tab Suspender 的开关需要这一点。获准查看你访问的网站的扩展，现在能得到每个标签页的地址和标题，和 Chrome、Firefox 一样。 ([#1043](https://github.com/ZigaoWang/zigzag/issues/1043))
- 指针移到折叠成图标的边栏上时，标签页上方那条线的末尾现在会显示“清除”，和展开的边栏里一样。这条线也在上下图标的正中间了。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 边栏折叠成图标时，点标签页上的 × 现在每次都能关闭，按多久都一样。之前在展宽的边栏里，按下时 × 可能会消失，标签页就关不掉。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 边栏折叠成图标时，指针停在第一个标签页上现在也会显示网页卡片，停在关着的文件夹上会显示里面的内容。指针不动、连续关闭标签页时，移到指针下的分屏浏览也有 × 了。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 在边栏里用鼠标中键点标签页的 × 或喇叭，现在会关闭标签页，和点这一行的其他地方一样。之前没有反应。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 边栏折叠成图标时，所有图标大小一致，底部按钮的间距和标签页一样；收回去的时候，地址和细线也不会再跳一下。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 分屏浏览时，点浮在页面上方的边栏，不会再切到它下面的那个页面。后退、重新载入和地址都作用于你所在的页面。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 分屏浏览时，抓住两个页面之间的分隔线不会再跳一下；双击让两边等宽，指针稍微滑动也不会被取消。离开分屏后马上回来，页面上不会再留下一张空白卡片。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 边栏折叠成图标、地址栏放在页面上方时，窗口按钮现在完整地待在地址栏里，不再压在页面的角上。设为“自动隐藏”时，它们会和地址栏一起隐藏，不会再落到最前面的几个图标上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 把打开着页面的已固定标签页或收藏拖到另一个个人资料的窗口的边栏里时，现在会先询问，和拖标签页一样，因为页面会在那里重新载入。以前已固定标签页不询问就重新载入，填写的内容会丢失；收藏则是选了“取消”，页面仍留在另一个窗口里。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 开着“退出前询问”时，即使打开了会监听你离开页面的网页 App，按 ⌘Q 现在也会询问。以前明明没有页面问过你，Zigzag 也可能直接退出。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Zigzag 正在问别的事（比如是否清除历史记录）时按 ⌘Q，现在会关掉那个提示，并在退出前询问（开着“退出前询问”或有文件在下载时）。以前 Zigzag 会直接退出。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 有文件在下载时，从程序坞或在其他 App 里退出 Zigzag，它现在会来到最前面询问。窗口缩在程序坞里时会重新出来询问。以前提示可能被其他 App 挡住，或者 Zigzag 不问就退出。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 开着“退出前询问”时，只开着 Zigzag Mini 或弹出式窗口，或者 Zigzag 的窗口都缩在程序坞里，按 ⌘Q 现在也会询问；窗口在程序坞里时，会有一个重新出来询问。以前 Zigzag 会直接退出。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 欢迎窗口开着时，按 ⌘N 或点按程序坞里的 Zigzag 图标，现在只会把它带到最前。以前每次还会多出一个看不见的浏览器窗口，从 Arc 或 Dia 导入的打开的标签页可能会跑到那里面。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 其他标签页里有打开 App 的询问在等着时，你正在看的网页现在也能照常询问：点按“启动会议”，询问会直接出现在当前网页上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 网页上的按钮在新窗口中打开邮件或 App 链接时，不会再留下一个空标签页。Zigzag 会在你点按的网页上询问，“始终允许”在那里也有效。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 网页要打开 App 时，如果你没勾选“始终允许”就点了打开，App 只会打开一次。会议网页紧接着重复发出链接时，不会再把 App 打开第二次。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 标签页休眠过，或者页面被 macOS 结束，回去时需要重新载入；现在即使没等它载入完就离开，页面回来时仍在你原来的位置，输入的文字也还在。以前两者都可能丢失。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 标签页休眠过，或者页面被 macOS 结束，需要重新载入却载入不了（例如没有联网）时，等它能载入了，仍会回到你原来的位置，输入的文字也还在。以前两者都会丢失。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 页面重新载入期间输入、之后已经发送或删除的文字，不会在载入完成后又出现在输入框里。以前如果中途切换过别的标签页，就可能这样。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 页面迟迟没有回来，或者你按了停止，最后的画面消失后，卡片上会显示网站的图标和名称。以前卡片是空白的。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 页面在后台被 macOS 结束后，如果你已经重新载入过（例如用“重新载入页面”），切换到这个标签页时不会再载入一次。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在 Zigzag 让标签页休眠的那一刻回到它，它现在会保持唤醒。以前页面可能会消失，并在你眼前重新载入。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 用 ⌘W 或 ⌫ 关闭选中的行，或用“清除”、“关闭其他标签页”、关闭分组或分屏浏览一次关闭多个标签页时，每个有可能丢失更改的页面现在都会像关闭单个标签页一样询问“要离开此页面吗？”，选“留下”就全部保持打开。移除已打开的固定页面或收藏时也会询问。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 你已切换到别的标签页，而原来的页面还在询问“要离开此页面吗？”时，再次关闭那个标签页或它所在的窗口，现在会把这个询问重新显示到前面，不再毫无反应。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 用 ⌫ 移除选中的标签页和固定页面后，按一次 ⌘Z 不仅会恢复标签页，原本打开的固定页面也会一起回来。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 打开标签页概览时，关闭前需要询问的页面现在会连同问题一起显示，不再被概览挡住。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在后台标签页里载入的外语网页，现在会在你切换到它的标签页时提示翻译；如果这种语言设为“总是翻译”，就会直接翻译。以前只有在你眼前载入的网页才会这样。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 翻译网页时，进度提示不再顶掉“撤销”或其他提示，切换到别的标签页也不会再让那条提示消失。是否翻译网页的询问会等那条提示消失后再出现。关于某个网页翻译的提示，现在会在你离开它的标签页时收起。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 网页刚开始翻译时点开链接，下一个网页不会再明明还是原文却显示为已翻译。它会照常提示翻译或自动翻译。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 从“正在播放”卡片暂停标签页后，再回到这个标签页，或在 Zigzag Mini 中打开它，网页自己的播放按钮现在可以正常使用了。以前要先离开这个标签页，再点卡片上的“播放”，里面的内容才能继续播放。通话和游戏的声音在网页上没有播放按钮，在网页里点一下或按任意键就会接着播放。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 标签页还在等扩展的页面时（比如刚重启后），你在里面打开别的网站，现在会一直留在那个网站，不会再跳到扩展的页面或“此扩展不在这里”的提示。已关闭的扩展，它的页面现在会马上说明。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 点按一个加载很慢的链接，再点按另一个，新页面出现之前，地址会一直是你看到的页面的地址。以前旧页面还在显示时，地址就可能变成第二个链接的地址。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在更新需要管理员密码的 Mac 上，Zigzag 不会再突然要求输入密码。更新会在更新卡片上等着，点按“更新”后才会要求输入密码。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 关闭“Beta 版更新”后，已经下载好的 Beta 版现在也会被丢弃。以前，下次退出或重新启动 Zigzag 时它还是会被安装。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 没有打开任何窗口时，“检查更新…”现在也会给出结果：会打开一个带有你的标签页的窗口，并在里面显示结果。“密码”等其他 Zigzag 窗口在前面时，浏览器窗口会移到前面来显示结果。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Zigzag 正在自行检查更新时，选择“检查更新…”现在也会给出结果。以前，“正在检查更新…”可能会直接消失，没有任何结果。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 找到更新但无法下载或安装时，Zigzag 现在会说明无法更新，而不是说无法检查更新。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 重新载入提交表单后打开的页面（比如下单或发帖后的页面）时，现在会先询问“要再次发送此表单吗？”。后退到需要重新载入的这类页面，或 Zigzag 因页面停止运行、标签页休眠而重新载入时也一样。选“取消”不会发送任何内容。以前会直接再次发送表单，不会询问。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 一打开页面就要求输入名称和密码的网站，现在又能看到登录表单了。以前表单其实在，只是看不见，页面看起来像一直在载入。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- PDF 或阅读器盖住页面时，页面的询问（比如网站登录）现在会显示在最上面。以前会被挡在下面，看不见。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在固定的页面或收藏上按住 ⌘ 点按的链接，现在会按点按的顺序排在标签页的最上面。以前顺序是反的。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 收藏在另一个空间里也打开着时，对它按 ⌘W 会让你留在当前空间，不再跳到另一个空间。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 和标签页并排的收藏，在另一个空间里使用时现在会单独显示，回到标签页所在的空间后，两者又会并排显示。以前在那边点按它会结束分屏。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 收藏里的分屏在另一个空间打开时，现在会一直保持并排。以前在那里固定或移动别的内容后，屏幕上可能只剩其中一个页面。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 你在别的空间时，如果某个空间原来显示的标签页被关闭或移走，回到那里会显示它最近用过的标签页，而不是空白页面。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 对正在看的固定页面选择“移到空间”，现在会和普通标签页一样，转到它旁边的标签页或你之前看的页面。以前移走的页面还会留在屏幕上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在另一个窗口或另一台 Mac 上移除收藏后，这里还开着的页面现在就是普通标签页。以前按 ⌘W 或点它的 × 可能没有反应。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在分屏浏览中点过另一个页面再回来后，对链接打开的页面按 ⌘W，现在会回到链接所在的页面，分屏仍留在屏幕上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 对固定页面旁边的标签页选择“添加到收藏”，只会添加这个标签页，固定的页面仍然固定。以前两个都会进收藏。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 把固定页面旁边的标签页移到另一个空间后，你会留在固定的页面上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 会跟随当前标签页的扩展，现在在你切换到另一个空间时也能跟上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 深色模式下，文件上方的“预览”和“原始”、“设置 › 网络”里的“代理”这类切换选项，现在会和浅色模式一样，把选中的一项显示得更亮、微微凸起。以前很难看出选的是哪一项。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在标签页中打开文件时，“已拷贝链接”这类提示和查找栏现在会显示在带文件名的那条栏下方，不再挡住上面的按钮。Zigzag Mini 里也一样。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在 CSV 文件中，数字列的表头现在和数字一样靠右对齐。Markdown 文件里已勾选的任务和 Zigzag 自己的复选框样式一致，并使用当前空间的颜色。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 错误页面上，“详细信息”里的文字现在在任何语言下都不会超出较窄的页面；“拷贝”显示“已拷贝”后片刻就会恢复；“设置 › 网络”这样的位置也不会再被拆成两行。日语里越过证书警告的按钮现在也和其他语言一样写明“仍然”。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 网站请求使用摄像头、位置或通知时，图标现在和问题的其他部分对齐，允许之后的提示也用同样的细线图标。在“网站设置”里，网站获准的内容更容易看清，“重置权限”也和上面的各项权限隔开了。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 对内部滚动的页面截整个页面后，点“拷贝”时，“已拷贝”不会再挡住“存储”；说明只截到屏幕上那部分的文字，在什么页面上都看得清。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在下载面板中，正在下载的项目下方的进度条现在能看清还差多少，已取消或文件已不在的下载也和其他项目一样清楚。点按正在下载的项目，让它完成后打开，它的标记现在会变成当前空间的颜色。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在下载规则、空间规则等表单中，菜单现在和字段一样宽，还有内容可以滚动时会显示一条细线。下载规则的说明就在它所解释的设置正下方。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- “入门”的第一步“打开一个新标签页”，圆环现在圈出边栏里的“新建标签页”，不再圈住地址。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- “入门”的卡片在深色模式下不再和页面混在一起，和空间编辑器之间也留出了间距。一行放不下时，卡片只有文字那么宽，不再横跨整个页面。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 边栏折叠成图标时，分屏浏览的几个页面现在共用一块底色，和收藏里的分屏浏览一样。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 边栏里分屏浏览的那一行，在显示页面标题时，现在也能看出 AI 应用正在使用哪个页面，标记是和单个标签页一样的小指针。交给 AI 应用的页面也有标记。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 把 Zigzag Mini 拉窄时，当前网站会在工具栏上保留得更久：先隐藏“在…中打开”上的快捷键，再缩短过长的空间名称。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在浅色视频上，小播放器的按钮更容易看清了：暂停时的播放按钮，以及指针所指的按钮。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在欢迎窗口中，如果 Mac 上没有其他浏览器，导入步骤现在会说明可以导入哪些文件，并显示醒目的“选取文件…”按钮。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 导入窗口会在每个未选中的浏览器旁显示一个空心圆圈，让你知道可以选它。停止导入时，不再说密码在边栏中；“撤销”也会清楚说明移除了什么。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 新标签页里，边栏地址框中的文字不会再被截断，任何语言都一样，折叠的边栏展开变宽时也是如此。在页面上方的栏里，地址现在位于地址框正中。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 窗口或分屏较窄时，书签页面列表上方的文件夹名称现在是一个菜单，可以选择任意文件夹。以前文件夹列表会消失，其他文件夹只能靠搜索找到。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Chrome 网上应用店里扩展页面上方的提示条，不再在你添加之前就说这个扩展可在 Zigzag 中使用；只有再试一次可能有用时，才会出现“再试一次”。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 一些较淡的文字和线条更容易看清了：历史记录、归档和书签里的网站和时间，命令栏里的附加信息，空复选框的边框，以及两个页面并排时你不在的那一页的顶栏。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))

## [1.1.0] - 2026-12-18

### 新功能
- 在页面的右键菜单中选择“在 Zigzag Mini 中打开区块”，可以只让页面的一部分保持可见，比如菜谱的配料：点一下那部分，它就会在开启“保持置顶”的 Mini 中打开，并缩放到窗口大小。Mini 工具栏上的“显示整个页面”会带回其余部分。感谢 [Lakeland97](https://github.com/Lakeland97)。([#784](https://github.com/ZigaoWang/zigzag/issues/784))
- 在空间的右键菜单中选择“按名称排序”，会把已固定的文件夹和已固定标签页按名称排好，文件夹在前，每个文件夹里面也一样。已固定的分屏浏览保持在一起，按一次 ⌘Z 就能全部还原。感谢 [datarip](https://github.com/datarip)。([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- “设置 › Zigzag Mini”新增“不使用时隐藏 Mini 的工具栏”，默认关闭：Mini 窗口显示整个页面，指针移到顶部附近时工具栏才会降下来。编辑地址或在页面中查找时它会一直显示。已打开的 Mini 会立即跟着变，页面上的 Mini 工具栏保持原样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#979](https://github.com/ZigaoWang/zigzag/issues/979))
- “设置 › 搜索 › 搜索范围”可以选择命令栏搜索哪些内容：打开的标签页、收藏、已固定标签页、书签、历史记录、已归档标签页和命令。默认和以前一样全部打开，输入的地址和网页搜索始终可用。感谢 [datarip](https://github.com/datarip)。 ([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 代理扩展的 PAC 脚本现在可以用了，比如 SwitchyOmega 的自动切换：每个网站按脚本的选择直连，或走 HTTP、HTTPS、SOCKS 代理，某个代理连不上时会试列表里的下一个。脚本出错会报告给扩展，网页随后直连，除非扩展要求必须用它的脚本。 ([#701](https://github.com/ZigaoWang/zigzag/issues/701))
- 终端里的编程代理可以用 `zigzag` 命令使用 Zigzag：和 AI 应用相同的工具，仅在“允许 AI 应用使用 Zigzag”打开时，且仅限你在“设置 › 自动化”中允许的标签页，和其他应用一样可用横条上的“停止”叫停。“Zigzag › 安装命令行工具…”会把它链接到 ~/.local/bin，`zigzag skill` 会输出代理需要知道的内容。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。 ([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- “设置 › 外观”新增“程序坞图标跟随空间”，默认关闭：Zigzag 在程序坞和 ⌘Tab 中的图标会变成你所在空间的颜色，切到别的应用时也保持这个颜色。无痕浏览窗口不会改变它。感谢 [Lakeland97](https://github.com/Lakeland97)。([#681](https://github.com/ZigaoWang/zigzag/issues/681))
- 已固定标签页的菜单里有了“显示为方块”，可以只把这一个标签页变成收藏下方的方块，这样同一个空间里一些已固定标签页是方块，其余仍是带名字的行。“显示为行”可以改回来。把行拖到方块之间它就变成方块，把方块拖到行之间它就变成行。没改过的已固定标签页和以前一样，按“设置 › 边栏 › 已固定标签页显示为方块”显示。感谢 [farfromrefug](https://github.com/farfromrefug)。([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- 把边栏拖窄，它会折叠成一列图标；再拖窄就隐藏。折叠后，收藏、已固定标签页和标签页以图标留在窗口边上，上面是窗口按钮、后退、前进和重新载入，最下面是当前空间。显示 › 将边栏折叠为图标也能折叠，隐藏边栏（⌃S）会按你离开时的样子把它带回来。 ([#737](https://github.com/ZigaoWang/zigzag/issues/737))
- Zigzag 中同时有勾选和快捷键的菜单（例如空间按钮的菜单和开发者工具），勾选现在像 Mac 自带菜单一样放在最前面，不会再盖住快捷键。 ([#737](https://github.com/ZigaoWang/zigzag/issues/737))
- “设置 › 通用”里的“恢复…”现在不只能恢复你的数据，还能回到上次更新前的版本。Zigzag 更新时会保留那一个之前的版本，连同更新前的空间、标签页和历史记录一起放回去，并在那个版本中重新启动。退回前的版本不会再自动安装，更新的版本照常会装。感谢 [Lakeland97](https://github.com/Lakeland97)。([#720](https://github.com/ZigaoWang/zigzag/issues/720))
- “设置 › 标签页 › ⌃Tab 切换到”多了第三个选项“这个空间里最近用过的标签页”：⌃Tab 只在你所在空间里最近用过的标签页之间切换，包括这个空间的收藏和固定标签页，不会把你带到别的空间。感谢 [fatyzzz](https://github.com/fatyzzz)。([#746](https://github.com/ZigaoWang/zigzag/issues/746))
- 设置 › 隐私新增“在无痕浏览窗口中显示收藏和已固定标签页”，默认开启。关闭后，无痕浏览窗口的边栏只显示它自己的标签页，不显示收藏、已固定标签页和文件夹，⌘1–⌘9 也只数这些标签页。普通窗口始终照常显示。感谢 [pranitnaik43](https://github.com/pranitnaik43)。([#885](https://github.com/ZigaoWang/zigzag/issues/885))
- “显示 › 分屏浏览 › 新建分屏浏览”（⌃⇧=）可以像 Arc 一样在当前页面旁边打开一个页面：命令栏和按 ⌘T 时一样弹出，你选的或输入的内容会以分屏的方式在右边打开。按 Esc 则一切不变。可以在“设置 › 快捷键”里改成别的按键。([#931](https://github.com/ZigaoWang/zigzag/issues/931))
- 显示 › 分屏浏览新增“在窗格中显示下一个标签页”和“在窗格中显示上一个标签页”（⌃⌘] 和 ⌃⌘[）：你所在的窗格会显示边栏中的下一个或上一个标签页，原来那个页面回到它自己的那一行。其他页面不变，所以可以一边开着笔记，一边在另一侧逐个看标签页。([#932](https://github.com/ZigaoWang/zigzag/issues/932))
- 在分屏浏览中把标签页拖到某个页面的中间，现在会替换那个页面，被替换的页面变回一个单独的标签页：左边是文章、右边是 Notion 时，把另一篇文章拖到左边页面的中间，分屏仍是两个页面。整个页面会高亮，卡片显示“在此处打开”。拖到靠近页面边缘的地方，仍会像以前一样拆分页面。([#933](https://github.com/ZigaoWang/zigzag/issues/933))
- 用 ⌘T 搜索时，打开着的 Zigzag Mini 窗口也会出现：输入 Mini 标题或网址的一部分，选择“切换到 Mini”，那个窗口就会来到最前面，最小化了也一样。无痕窗口只列出自己的 Mini；在“设置 › 搜索 › 搜索范围”里关掉打开的标签页，Mini 也不会出现。有 Mini 开着时，边栏“下载”旁会出现一个 Zigzag Mini 按钮，显示开着几个：点它列出这些 Mini，选一个就把它带到最前面，点 × 就关掉它。感谢 [bkonia](https://github.com/bkonia) 的建议。([#304](https://github.com/ZigaoWang/zigzag/issues/304))
- 程序坞图标菜单里的“在‘访达’中显示问题报告”会写好问题报告并在“访达”中显示，窗口或菜单栏没反应时也能用。报告还会写明那一刻点按和按键都送到了哪里。 ([#993](https://github.com/ZigaoWang/zigzag/issues/993))
- ⌘-点击和 ⇧-点击可将侧边栏文件夹与标签页、固定页面一起选中。可一起拖动选中的行，或通过右键菜单移动它们，按一次 ⌘Z 即可全部还原。感谢 [datarip](https://github.com/datarip)。([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 在“设置 › 个人资料”中拖移个人资料即可更改顺序，第一个始终在最前面。这个顺序会用在所有列出个人资料的地方，比如空间的“个人资料”菜单和“移到空间”。个人资料现在也可以有图标，符号或表情符号都行：点按它的面板顶部的图片即可选择。图标会显示在原来个人资料图片的位置，顺序和图标都会通过 iCloud 同步。 ([#994](https://github.com/ZigaoWang/zigzag/issues/994))
- 有不止一份个人资料时，文件 › 从其他浏览器导入… 会列出你的其他 Zigzag 个人资料，比如 Zigzag (工作)：选一份，就能把它的书签直接带到“导入到”所选的个人资料里，不用先导出再导入。它的书签栏进到你的书签栏，其余进到其他书签，文件夹一起过来，不会重复添加，停止后点“撤销”就能拿回去。书签来源的个人资料保持不变。书签 › 导入书签… 也会列出你的其他个人资料。 ([#995](https://github.com/ZigaoWang/zigzag/issues/995))
- 在“设置 › 网络”中可为每份个人资料设置代理。“系统”和以前一样使用 Mac 的设置；“直连”即使 Mac 指定了代理也不经过代理；“手动”经由你输入的 HTTP、HTTPS 或 SOCKS5 服务器，可选的用户名和密码仅存储在这台 Mac 的钥匙串中，还能设置不使用代理的地址。无痕浏览窗口使用其个人资料的设置，设置只保留在这台 Mac 上。设置了代理的扩展在开启期间仍然优先，设置中会显示是哪个扩展。感谢 [Herb-jdk22](https://github.com/Herb-jdk22)。([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- “设置 › 网络”现在也可以为每个个人资料设置安全 DNS：Cloudflare、Google、Quad9 或你输入的 DNS over HTTPS 服务器会加密查找该个人资料的网页和 Zigzag 自己请求的地址；无法连接时，网页不会改用未加密的查找，而是直接载入失败。打开之前它是关闭的，在“系统”和“直连”下生效；如果改由代理查找地址，设置里会说明。这项设置只留在这台 Mac 上。感谢 [Herb-jdk22](https://github.com/Herb-jdk22)。([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 在侧边栏拖动一行时，现在可以用鼠标滚轮或触控板滚动指针下的列表，在本窗口和正拖过的另一个窗口都可以，线条会跟着滚到指针下的行走。在收藏上滚动时，滚动的是收藏。感谢 [datarip](https://github.com/datarip)。 ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 收藏里或已固定方块上的分屏浏览现在可以加入第三个和第四个页面：把标签页、已固定标签页或收藏拖到它的中间，和拖到分屏浏览的行上一样。任何页面都可以拖到另一个页面的中间，不管它们各自放在哪里，两个页面会留在被拖到的那个页面所在的位置。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 现在任何标签页都可以固定和添加到收藏：设置、历史记录等 Zigzag 自己的页面、空白页，还有空的新标签页。重新打开 Zigzag 后它们也能打开，固定的新标签页会和按 ⌘T 一样打开：新标签页栏出现在当前页面上方。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 页面已载入的已固定标签页或收藏，右键菜单现在和标签页一样有“重新载入页面”和“复制标签页”。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 已固定标签页和收藏的菜单里现在也有“在分屏浏览中打开”，“新建分屏浏览”（⌃⇧=）也能在它们上面用：页面会在当前页面旁边打开，已固定的内容保持不变。在已固定或收藏里的分屏浏览上，新页面会加入这个分屏浏览，最多四个页面。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- “在窗格中显示下一个标签页”和“在窗格中显示上一个标签页”现在在已固定或收藏里的分屏浏览中也能用：窗格会依次显示旁边的已固定标签页或收藏，离开的页面单独保持固定。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 把标签页拖到已固定或收藏里的分屏浏览旁边的页面上，它会加入这个分屏浏览；拖到其中一个页面的中间，它会取代那个页面，和标签页的分屏浏览一样。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 页面已载入的已固定标签页或收藏，现在在菜单和菜单栏里都有“让页面休眠”。实时文件夹里的页面，菜单里现在也有“重新载入页面”“复制标签页”“将标签页静音”和“让页面休眠”。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 按住 ⌥，可以把分屏浏览里的一个页面从侧边栏的行或方块里拖出来：它会离开分屏浏览，单独放在你松手的位置；拖到另一个标签页、已固定标签页或收藏的中间，就会加入那一项。不按 ⌥ 时和以前一样，整个分屏浏览一起移动。收藏里分屏浏览的页面，也可以像已固定的页面那样，拖页面上方的栏把它拖出来。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 把收藏或已固定方块拖到侧边栏的列表上时，可以像行一样拖到标签页或已固定标签页的中间，组成分屏浏览。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 把已固定标签页或收藏拖出来，在所有窗口之外松手，会在那里的新窗口中打开，原来的固定或收藏保持不变。按住 ⌥ 从分屏浏览里拖出的单个页面也一样；标签页的页面会移到新窗口。在新窗口里按一次 ⌘Z 即可全部恢复原样。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- “设置 › 边栏”的“从屏幕边缘拉出边栏”下新增“只在窗口所在的桌面”，默认关闭：打开后，边栏只在浏览器窗口所在的 macOS 桌面和显示器上拉出。有多个 Zigzag 窗口时，屏幕边缘现在会拉出你所在桌面和显示器上最近使用的窗口（如果那里有的话）。感谢 [datarip](https://github.com/datarip)。([#1026](https://github.com/ZigaoWang/zigzag/issues/1026))
- “设置”新增四个选项，默认都和现在的样子一样。关闭“‘标签页’字样”，打开的标签页上方的文字会换成一条细线；关闭“‘新建标签页’行”，边栏里就没有这一行；把“地址栏宽度”设为“宽”，页面上方的地址会更长；把“地址中的星标”设为“指向时”，只有指向地址时才显示星标。已固定的页面始终显示星标，⌘T 仍然照常新建标签页。([#1030](https://github.com/ZigaoWang/zigzag/issues/1030))
- “设置 › 外观 › 地址显示”可以从“仅网站”改为“完整地址”：边栏和页面上方的栏会同时显示地址的其余部分。网站部分颜色更深，地址太长时只省略末尾，不会省略网站。感谢 [farfromrefug](https://github.com/farfromrefug)。([#1036](https://github.com/ZigaoWang/zigzag/issues/1036))
- 把多个链接（每行一个）粘贴到 ⌘T 或地址中，第一行就能按顺序在标签页中打开全部链接，切换到某个标签页时才加载它。链接前带标题的行和 Markdown 链接也可以，超过 10 个链接会先询问，按一次 ⌘Z 就能全部关闭。感谢 [farfromrefug](https://github.com/farfromrefug)。([#1037](https://github.com/ZigaoWang/zigzag/issues/1037))
- “设置 › 外观 › 在空白页面显示搜索”（默认关闭）会在空间没有打开标签页时，在标志下方显示搜索栏和你的收藏。点按搜索栏或直接开始输入，命令栏就会在原位打开。无痕浏览窗口只有搜索栏。感谢 [ethdev279](https://github.com/ethdev279)。([#1035](https://github.com/ZigaoWang/zigzag/issues/1035))

### 更改
- 在侧边栏拖动固定页面和文件夹时，会正好落在线条指示的位置。在打开的文件夹名称正下方松开，会放进它的最上面；在它最后一行下方，往右移一格就留在文件夹里。拖着停在关着的文件夹上它会打开，靠近列表上下边缘时列表会滚动，空文件夹保持原位，一次 ⌘Z 就能撤销移动。感谢 [datarip](https://github.com/datarip)。([#729](https://github.com/ZigaoWang/zigzag/pull/729))
- 把标签页或固定行拖到另一个窗口的侧边栏，会落在那个窗口线条指示的位置，选中的标签页也会一起过去。在那个窗口的固定行之间松开的标签页会固定在那里，松在它的收藏上的会变成收藏。感谢 [datarip](https://github.com/datarip)。 ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 在侧边栏拖动一行时，半透明的副本现在挂在指针的右下方，指示落点和缩进的线条不再被副本挡住。感谢 [datarip](https://github.com/datarip)。 ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 在从屏幕边缘拉出的侧边栏里，点按休眠标签页的卡片，现在会在面板里原地唤醒它的页面，直接就能输入，和点按没在休眠的页面一样。以前面板会收起，浏览器窗口带着那个标签页跳到前面。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#797](https://github.com/ZigaoWang/zigzag/issues/797))
- 指针移到折叠成图标的边栏上，边栏现在会立刻在原地变宽，移开就重新折叠：什么都不会移动，图标和按钮旁边显示名称，地址栏在窗口按钮旁边，分屏浏览每个页面占一行。“显示 › 边栏”和右键点边栏按钮可以选择展开、折叠或隐藏。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 边栏折叠成图标时，收藏和标签页现在紧接着窗口按钮往下排。指针移上去，后退、前进、重新载入和边栏按钮会出现在窗口按钮旁边，地址在它们下面，其他东西都不动。空间键的菜单不再用勾号，而是把你所在空间的图标和名称显示成强调色，所有项目都对齐了。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 边栏按钮和 ⌃S 现在会打开折叠的边栏，而不是把它隐藏；关掉打开的边栏时，按“设置 › 边栏 › 边栏关闭时”里选的方式来：像以前一样隐藏，或折叠成图标。在“显示 › 边栏”里选“折叠”或“隐藏”，或把边栏拖窄到折叠或隐藏，也会改成这个选择。如果你的边栏本来就是折叠的，它一开始就是“折叠成图标”，你那边什么都不会变。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 折叠成图标的边栏更舒展了：方块之间、分屏浏览的页面之间现在都隔 4 点，不管折叠还是变宽，图标之间的距离都和打开的边栏里每行的间距一样。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 指针移到折叠成图标的边栏上时，边栏按钮、后退、前进、重新载入和地址现在都和展开的边栏里的位置一样：边栏按钮紧跟在窗口按钮后面，另外三个在另一端。全屏时也一样。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))

### 修复
- 在从屏幕边缘拉出的侧边栏里，指针停在已固定标签页或收藏的方块上，现在会像停在标签页的行上一样，把它的页面拉到侧边栏旁边。分屏或方块组的方块上，出来的是指针下那一部分的页面。 感谢 [Lakeland97](https://github.com/Lakeland97) 的反馈。 ([#982](https://github.com/ZigaoWang/zigzag/issues/982))
- 实时文件夹现在会保留只有 magnet: 链接的订阅条目，并用链接里的名称作标题。打开一条会交给你的链接规则或打开 magnet 链接的应用，不会留下标签页。 感谢 [Lakeland97](https://github.com/Lakeland97) 的反馈。 ([#976](https://github.com/ZigaoWang/zigzag/issues/976))
- 开启“双指捏合以显示所有标签页”时，在地图或其他自行处理捏合的页面上捏合，触控板和触摸屏上的捏合都会留在页面里，不再显示所有标签页。感谢 [Lakeland97](https://github.com/Lakeland97)。([#974](https://github.com/ZigaoWang/zigzag/issues/974))
- 地址栏设为“自动隐藏”时，加载时就打开了滚动上报的页面会继续跟随滚动，指针移到窗口顶部会让栏回来；在“显示所有标签页”中用触控板在卡片上向外捏合会打开该卡片。感谢 [Lakeland97](https://github.com/Lakeland97)。([#972](https://github.com/ZigaoWang/zigzag/issues/972))
- 在边栏里拖到新位置的行，放下后总会显示出来，即使 Mac 的显示器恰好在那时关闭。之前它可能一直不可见，直到列表重新绘制。 ([#969](https://github.com/ZigaoWang/zigzag/issues/969))
- “网站搜索”现在会在你在网站的文本框中按 Enter 键，且到达的地址中有一个新的或改动过的查询参数、其值与你输入的内容完全相同时记住这个网站，就像 Yandex 那样，因此搜索框不提交普通 HTML 表单的网站也能被记住。它会等待 Enter 键发起的跳转，忽略其他参数也带有这些字词、或之前地址里已有这些字词的地址，并且单纯访问网站时绝不会获取它的 OpenSearch 描述；如果页面在搜索过程中指明了描述，仍会优先使用它。感谢 [Lakeland97](https://github.com/Lakeland97)。([#791](https://github.com/ZigaoWang/zigzag/issues/791))
- 已固定标签页和收藏有几千个时，在命令栏里输入也跟手了。Zigzag 不再每输入一个字就把它们全部过一遍，结果和地址补全都和以前一样。感谢 [datarip](https://github.com/datarip)。([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 在命令栏补全的地址上接着输入时，补全的其余部分会一直显示。以前每输入一个字，都会短暂退回到只有你输入的部分。感谢 [datarip](https://github.com/datarip)。([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 已固定标签页和收藏有几千个时，改动或 iCloud 同步后保存它们，窗口不会再卡一下。感谢 [datarip](https://github.com/datarip)。([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 在“设置 › 隐私 › 网站”里更改或移除某个网站的用户代理，现在会像在“网站设置”里一样，立即重新载入它已打开的标签页。感谢 [Lakeland97](https://github.com/Lakeland97)。([#860](https://github.com/ZigaoWang/zigzag/issues/860))
- 更新广告拦截的列表和脚本时，Zigzag 不再向托管它们的网站报出自己的名字：这些下载以及设置时获取的图标，现在发送的浏览器标识与你打开的网页相同。 ([#816](https://github.com/ZigaoWang/zigzag/issues/816))
- 存储的密码、“保留 Cookie”以及开在同一网站标签页旁边的新标签页，现在会把国际化域名的各个部分（比如 shop.bücher.de 和 www.bücher.de）当作同一个网站，和其他域名一样。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#857](https://github.com/ZigaoWang/zigzag/issues/857))
- 这台 Mac 上地址像 app.localhost、127.0.0.2 或 [::ffff:127.0.0.1] 这样的程序，现在在 Zigzag 检查的所有地方都算作这台 Mac，和 localhost、127.0.0.1 一样：扩展连到它的 WebSocket 能连上，下载规则也能把链接发给它。感谢 [Lakeland97](https://github.com/Lakeland97)。([#855](https://github.com/ZigaoWang/zigzag/issues/855))
- 从已固定标签页、收藏或已安装应用打开 Apple 或 SAML 登录页的链接，现在和其他登录页一样留在原处；“历史记录”菜单现在也不再列出网站的 /login 页面这类登录页，和 Google、Microsoft 的登录页一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#858](https://github.com/ZigaoWang/zigzag/issues/858))
- 导出数据时，历史记录很长也不会再卡住 Zigzag：备份在后台读取和编码，耗时较长时会显示通知和“取消”，之后才出现存储面板。无法存下全部文件的导出现在不会留下任何文件，并会如实说明，而不是在有文件留下时提示什么都没保存。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#839](https://github.com/ZigaoWang/zigzag/issues/839), [#876](https://github.com/ZigaoWang/zigzag/issues/876))
- 恢复大型备份时不会再卡住 Zigzag：文件在后台读取，成千上万的文件夹、空间或网站规则也能瞬间合并，而不是要等几分钟。超过 2 GB 的文件不会被读取，而是显示一条消息拒绝。 ([#830](https://github.com/ZigaoWang/zigzag/issues/830))
- “设为默认浏览器”现在会在 macOS 没有更改你的默认浏览器时说明，例如在拒绝更改的受管理 Mac 上，并指向“系统设置 › 桌面与程序坞”。取消 macOS 的询问时，仍然什么都不提示。感谢 [Lakeland97](https://github.com/Lakeland97)。([#873](https://github.com/ZigaoWang/zigzag/issues/873))
- 在阅读器中打开查找栏时按 Esc，现在只会关闭查找栏，文章保持打开。感谢 [Lakeland97](https://github.com/Lakeland97)。([#918](https://github.com/ZigaoWang/zigzag/issues/918))
- 标签页关闭或其页面消失后，迷你播放器不再继续向已关闭标签页的页面询问视频。感谢 [Lakeland97](https://github.com/Lakeland97)。([#852](https://github.com/ZigaoWang/zigzag/issues/852))
- 隐藏侧边栏后把它拉出到网页上方时，浮动的迷你播放器不再挡住它：侧边栏滑出时迷你播放器会让到一旁，侧边栏收回后再回到原位。感谢 [Lakeland97](https://github.com/Lakeland97)。([#944](https://github.com/ZigaoWang/zigzag/issues/944))
- 带有你所选文件（可能正在上传）的标签页，现在会保持唤醒半小时，而不是在不可见时休眠并重新载入、导致上传被取消。内存不足时仍会休眠。感谢 [Lakeland97](https://github.com/Lakeland97)。([#877](https://github.com/ZigaoWang/zigzag/issues/877))
- Zigzag 自己的更新源和广告过滤列表现在只通过 https 获取。网页仍像以前一样可以加载普通 http，你的 Mac 或网络上的服务也照常可用。感谢 [Lakeland97](https://github.com/Lakeland97)。([#809](https://github.com/ZigaoWang/zigzag/issues/809))
- 就地更新的 App 现在会在文件夹列表里显示新图标，不会一直显示旧图标直到 Zigzag 重新启动；图标缓存满了时，最久没用过的图标先移除。感谢 [Lakeland97](https://github.com/Lakeland97)。([#866](https://github.com/ZigaoWang/zigzag/issues/866))
- 文件头里写着大到无法计数的尺寸的图片，现在会像其他读不了的图片一样被拒绝。感谢 [Lakeland97](https://github.com/Lakeland97)。([#828](https://github.com/ZigaoWang/zigzag/issues/828))
- Zigzag 为网站调用这台 Mac 上的 App 时，App 的回应现在会在接收过程中到 32 MB 就截断，标头到 64 KB 就截断，所以一直发个不停的 App 没法占满内存。感谢 [Lakeland97](https://github.com/Lakeland97)。([#822](https://github.com/ZigaoWang/zigzag/issues/822))
- PDF 的页面尺寸和文字位置现在无论字节怎么对齐都能正确读取，以半个尺寸或半个方框结尾的回应会被拒绝，不会只用一半。感谢 [Lakeland97](https://github.com/Lakeland97)。([#834](https://github.com/ZigaoWang/zigzag/issues/834))
- Zigzag 的 PDF 查看器现在同时打开的 PDF 合计最多 1 GB，每次同时打开两个；超出的 PDF 用 WebKit 自带的查看器显示。单个 PDF 仍然可以到 512 MB。以前所有 PDF 合起来没有上限，还能同时打开六个，可能占用好几 GB 内存。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#826](https://github.com/ZigaoWang/zigzag/issues/826))
- 有一张巨大图形或图片的深色 PDF 页面，不会再让 PDF 查看器一直忙到放弃、改用 WebKit 的查看器：查找照片会按时停下，找到的照片保留原本的颜色。PDF 里照片的位置现在最多只记 256 页，读很长的 PDF 时内存不会越用越多。感谢 [Lakeland97](https://github.com/Lakeland97)。([#832](https://github.com/ZigaoWang/zigzag/issues/832))
- 在文字多到超过 32 MB 的 PDF 里查找，现在会什么都找不到，而不是每次查找都把全部文字重新读进内存。页面照常显示，文字也照常可以选中。感谢 [Lakeland97](https://github.com/Lakeland97)。([#825](https://github.com/ZigaoWang/zigzag/issues/825))
- 通过大量嵌套副本、巨大的滤镜或接近最大数值的尺寸，被做成会膨胀成巨大图形的 SVG 图标或图片，现在会在绘制前被拒绝，和其他读不了的图片一样。普通的 SVG，包括大地图和 Illustrator 文件，照常绘制。感谢 [Lakeland97](https://github.com/Lakeland97)。([#829](https://github.com/ZigaoWang/zigzag/issues/829))
- 历史记录、书签和归档页面现在只运行自己的脚本，不从网络加载任何内容，页面上显示的名称永远无法在那里运行代码。这些页面中的文字现在统一在一处转义，包括单引号。 ([#864](https://github.com/ZigaoWang/zigzag/issues/864), [#880](https://github.com/ZigaoWang/zigzag/issues/880), [#881](https://github.com/ZigaoWang/zigzag/issues/881))
- 会话 Cookie 和标签页的 sessionStorage 现在用钥匙串里的密钥加密保存，每个个人资料一把，所以复制 Zigzag 的文件夹不会再连带复制登录状态。之前的文件照常读取，并在下次启动时加密；读不到钥匙串时，文件会保留，绝不会换成可读的副本。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#807](https://github.com/ZigaoWang/zigzag/issues/807))
- 扩展开始的下载和截取图片的文件名，现在和其他下载一样经过文件名检查：去掉看不见的字符和改变文字方向的字符，名称不能以点或短横线开头，过长的名称按字节大小截短，保证总能存到磁盘上。 ([#813](https://github.com/ZigaoWang/zigzag/issues/813), [#814](https://github.com/ZigaoWang/zigzag/issues/814))
- 网站不能再在你刚在别的标签页或窗口里点按或输入之后，或者把脚本说成点按，就弹出通知或 WebRTC 的询问。现在只有你在这个页面里亲自点按或按键之后才会询问。 ([#806](https://github.com/ZigaoWang/zigzag/issues/806))
- 网站的图标现在只会从真正公开的地址获取，按它的名称解析到的地址来检查。以前 Zigzag 只看名称，网页可以把图标指向这台 Mac，或它所在网络里的路由器、打印机、NAS，让 Zigzag 自己去发请求；重定向现在也同样检查。在自己解析名称的代理后面，比如 Clash 的 fake-IP 模式，图标照样通过代理获取。 ([#803](https://github.com/ZigaoWang/zigzag/issues/803))
- 扩展的“覆盖”现在只会替换这个扩展真正存下的那个文件，不会替换之后占用这个名称的文件，比如它的下载失败了，或者那个文件是你自己建的。这时下载会用新名称存在旁边。 ([#815](https://github.com/ZigaoWang/zigzag/issues/815))
- 页面的深色外观从一开始就是对的。以前标签页的第一个页面会用“没有地址”的设置开始，网站自己的修正（比如 IMDb 的）要等关掉再打开深色页面才会生效，已经变深的页面也不会接受之后才到的修正。 ([#794](https://github.com/ZigaoWang/zigzag/issues/794))
- 网站不能再通过页面脚本发送消息的处理程序名称认出 Zigzag：每个名称都在 Zigzag 启动时随机生成，网站找 `zigzagPageError` 或任何它知道的名称都找不到。 ([#804](https://github.com/ZigaoWang/zigzag/issues/804))
- 没有任何空间的资料库文件现在会像无法读取的文件一样被放到一边，启动时显示提示，而不会被新的资料库覆盖。以前，其中的所有收藏、分屏和设置都会被替换。 ([#841](https://github.com/ZigaoWang/zigzag/issues/841))
- 打开 Zigzag 时如果历史记录文件被占用，你访问的页面在退出时不会再丢失：Zigzag 会继续尝试打开文件，打开后保存这些页面，如果一直被占用会提示一次。导入历史记录现在要么全部添加，要么一页都不加，失败时会告诉你。 ([#844](https://github.com/ZigaoWang/zigzag/issues/844), [#845](https://github.com/ZigaoWang/zigzag/issues/845))
- 退出时的提示现在只计算会暂停、下次启动后能继续的下载，并清楚说明哪些会被取消，比如页面自己生成的文件或无痕浏览窗口里的下载。下载列表也会在 Zigzag 结束前写入磁盘。 ([#846](https://github.com/ZigaoWang/zigzag/issues/846), [#869](https://github.com/ZigaoWang/zigzag/issues/869))
- 导入过程中停止导入或关闭导入窗口时，现在会先询问，并说明已经导入的内容：“保留已导入的内容”会将摘要留在屏幕上，“撤销”会收回此前导入且此后未发生变化的空间、书签、密码、历史记录和登录状态。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#872](https://github.com/ZigaoWang/zigzag/issues/872))
- 书签、下载和下载规则现在能察觉由较新版本 Zigzag 写入的文件或无法读取的文件：较新的文件保持原样，绝不会被覆盖；无法读取的文件会放在旁边保留，并有提示说明，而不是让列表直接从空白开始。 ([#840](https://github.com/ZigaoWang/zigzag/issues/840))
- 从屏幕边缘拉出的侧边栏里的页面，不会再让浏览器页面一片空白、没有标签页能接收键盘，直到重启 Zigzag。收起途中被打断的页面现在总会回到它的标签页。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#798](https://github.com/ZigaoWang/zigzag/issues/798))
- 点进从屏幕边缘拉出的侧边栏里的页面后，把指针移开，键盘会回到你原来在用的应用，而不是把浏览器窗口带到前面。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#799](https://github.com/ZigaoWang/zigzag/issues/799))
- ⌘L 在地址显示的地方直接编辑地址，并选中它：在页面上方的栏里，或者在边栏里。隐藏边栏、页面上方也没有栏时，现在会在你所在的分屏页面上方的栏里打开，或在页面顶部、栏里地址所在的位置打开，而不是在窗口中间打开命令栏。 ([#733](https://github.com/ZigaoWang/zigzag/issues/733))
- 在“查找”显示很多匹配项时滚动 PDF 也很流畅。以前每个滚动进视野的页面都要把文档里所有匹配项过一遍，找出自己的。感谢 [fatyzzz](https://github.com/fatyzzz)。([#776](https://github.com/ZigaoWang/zigzag/pull/776))
- 固定页面很多时，网站图标陆续到来的过程中边栏不再变慢。以前每来一个图标，每一行固定页面都要把整个资料库重新找一遍，看是不是自己的。感谢 [fatyzzz](https://github.com/fatyzzz)。([#777](https://github.com/ZigaoWang/zigzag/pull/777))
- 检查网站能做什么（每个网页和标签页都会做）不再每次都把所有保存的网站权限重新过一遍，所以保存的答复和标签页很多时，占用主线程的时间更少。只有在权限有变化后才重新汇总。感谢 [fatyzzz](https://github.com/fatyzzz)。([#778](https://github.com/ZigaoWang/zigzag/pull/778))
- 在标签页里打开装着几百个应用的文件夹浏览时，不再一遍遍重画每个图标：Zigzag 存够 400 个图标后，每来一个新的只放掉一个，而不是全部清空。感谢 [fatyzzz](https://github.com/fatyzzz)。([#779](https://github.com/ZigaoWang/zigzag/pull/779))
- 在“历史记录”页面移除某个网站的所有页面现在很快，即使你访问过这个网站几千次。以前 Zigzag 一页一页地删，可能会有一阵子没有响应。感谢 [fatyzzz](https://github.com/fatyzzz)。([#780](https://github.com/ZigaoWang/zigzag/pull/780))
- 拖动命令栏更跟手了。以前拖动时鼠标每动一下，Zigzag 都要把你的标签页、书签和历史记录重新排序一遍，即使列表的空间没变。感谢 [fatyzzz](https://github.com/fatyzzz)。([#782](https://github.com/ZigaoWang/zigzag/pull/782))
- Zigzag 打开后的第一次保存不再把每个标签页的后退和前进记录重新写到磁盘上。以前即使什么都没变也会全部重写，开着很多标签页时第一次保存做了很多无用功。感谢 [fatyzzz](https://github.com/fatyzzz)。([#783](https://github.com/ZigaoWang/zigzag/pull/783))
- 翻译很长的页面不再越往后越慢。以前每一轮都要把还在等待的每一段文字重新看一遍，所以长页面越往后的轮次花的时间越长。感谢 [fatyzzz](https://github.com/fatyzzz)。([#781](https://github.com/ZigaoWang/zigzag/pull/781))
- 在 Zigzag Mini 或已安装应用的窗口里打开的 PDF，现在和标签页里一样用 Zigzag 的 PDF 查看器显示，工具栏、查找、缩放和深色页面都一样。以前除非标签页移过去时已经在显示这个 PDF，否则会用 WebKit 自带的查看器显示。 ([#901](https://github.com/ZigaoWang/zigzag/issues/901))
- Zigzag 为网站调用这台 Mac 上的应用时，Cookie 只会发送到它自己的路径及其下级路径：/a 的 Cookie 会发送到 /a 和 /a/b，不再发送到 /abc。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#821](https://github.com/ZigaoWang/zigzag/issues/821))
- AI 应用从你的网页拿到的内容，现在不只在回答的文字里，在回答的数据里也标明是网站写的，所以读取数据的应用也知道不能把网页上的话当作指令。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#819](https://github.com/ZigaoWang/zigzag/issues/819))
- 这份 Zigzag 里缺少 zigzag 命令时，“安装命令行工具…”现在会用你的语言说明。以前只有这一句是英文。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#878](https://github.com/ZigaoWang/zigzag/issues/878))
- 页面在阅读器读取时变了（比如网站把你转到了别的页面），阅读器不会再显示错的文章。现在只有你还在打开阅读器的那个页面上时，它才会打开。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#850](https://github.com/ZigaoWang/zigzag/issues/850))
- 清除 Cookie 时，现在会说明网站存储的数据也会删除，比如草稿和离线副本，而且无法撤销；按钮叫“清除 Cookie 和存储的数据”。以前只说你会退出登录。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#870](https://github.com/ZigaoWang/zigzag/issues/870))
- 在另一台 Mac 上更改的收藏分屏布局现在会同步过来：两台 Mac 的分屏页面相同，但比例、方向或拼贴布局不同时，不再各自保留自己的布局并互相传回。 ([#847](https://github.com/ZigaoWang/zigzag/issues/847))
- 固定在空间里的分屏也一样：在另一台 Mac 上更改的布局现在会同步过来，不再被传回去。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#914](https://github.com/ZigaoWang/zigzag/issues/914))
- 打开一个被移动、删除或无法启动的已安装 App 时，现在会说明原因，并提供“重新安装”和“在‘访达’中显示”，而不是什么也不做。已安装 App 的小 App 也只会在代码签名有效的 Zigzag 中打开。 ([#875](https://github.com/ZigaoWang/zigzag/issues/875), [#835](https://github.com/ZigaoWang/zigzag/issues/835))
- WebKit 更新去掉它所用的私有开关时，“防止 WebRTC 泄露 IP 地址”不会再悄悄失效：如果你开着这项保护，WebRTC 会在所有网站上继续被阻止，“设置 › 隐私”会说明这个开关没了，你仍可以在那里关掉保护。保护关着时，网页照常可以用 WebRTC。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#812](https://github.com/ZigaoWang/zigzag/issues/812))
- 你选择信任的本地服务器证书，现在只在你信任它的那个个人资料里有效，不会再让其他个人资料也不再警告。以前信任过的服务器，在你现有的每个个人资料里都继续受信任。开发者模式现在只为这台 Mac 上的页面接受本地服务器的证书，不再为别处列出的网站接受。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#810](https://github.com/ZigaoWang/zigzag/issues/810), [#811](https://github.com/ZigaoWang/zigzag/issues/811))
- 网站权限和记住的客户端证书现在属于你给出它们的那个个人资料。在一个个人资料里对摄像头、麦克风、位置、通知、弹出式窗口、下载、App 或证书的回答，不再在其他个人资料里生效；“重置权限”和“全部重置…”也只清除那个个人资料的回答。你以前给出的回答会保留在你现有的每个个人资料里，所以不会有网站再问一次。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#802](https://github.com/ZigaoWang/zigzag/issues/802))
- “设置 › 搜索 › 编辑网站”中搜索地址输入框里的示例搜索，现在会用你的语言显示。下方示例改为显示“搜索词”标记，而不是编造的搜索；粘贴的地址删掉了搜索词，比如 `?s=`，现在也能用：被清空的部分就是搜索词的位置。感谢 [Lakeland97](https://github.com/Lakeland97)。([#792](https://github.com/ZigaoWang/zigzag/issues/792))
- 地址栏自动补全的结果正好是“用 Tab 键搜索”的关键词时，按 Tab 现在会直接进入该网站的搜索，和完整输入关键词一样。以前只会补全这个词。感谢 [Lakeland97](https://github.com/Lakeland97)。([#790](https://github.com/ZigaoWang/zigzag/issues/790))
- 从其他应用打开、在 Zigzag Mini 中显示的链接，现在会遵循你的网站规则：Mini 在规则指定的空间里打开，使用该空间的配置文件和登录状态，而不是主窗口当前显示的空间。在 Mini 里点开的链接仍然留在原处。感谢 [kzbt](https://github.com/kzbt)。([#884](https://github.com/ZigaoWang/zigzag/issues/884))
- 网页通过扩展的代理（比如 ZeroOmega）访问时，网站图标现在也能加载了。Zigzag 会通过和网页相同的代理获取图标，地址检查和以前一样。感谢 [chiimagnus](https://github.com/chiimagnus)。([#789](https://github.com/ZigaoWang/zigzag/issues/789))
- 地址栏把你输入的内容自动补全成一个“用 Tab 键搜索”的网站（它的关键词，或 yandex.com 这样的地址）时，现在会显示“搜索”和网站名称，按 Tab 就进入该网站的搜索，和完整输入一样。以前按 Tab 只会补全这个词。→ 和 End 仍然只是接受补全。感谢 [Lakeland97](https://github.com/Lakeland97)。([#790](https://github.com/ZigaoWang/zigzag/issues/790))
- 窗口关闭时正在显示的标签页预览，不会再不停唤醒 Zigzag，也不会在后台一直给那个标签页拍图了。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#851](https://github.com/ZigaoWang/zigzag/issues/851))
- 关闭弹出式窗口、已安装 App 的窗口或 Zigzag Mini 时，如果页面有可能丢失的更改，现在会像关闭标签页一样询问“要离开此页面吗？”，选“留下”窗口就保持打开。退出时也会询问弹出式窗口里的页面。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#871](https://github.com/ZigaoWang/zigzag/issues/871))
- “恢复…”只能放回部分数据时，Zigzag 现在会在启动时说明，而不是当作已经成功，恢复前数据的备份也会保留。恢复根本无法开始时，比如磁盘已满，Zigzag 会说明，并且不会重新启动。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#837](https://github.com/ZigaoWang/zigzag/issues/837))
- 弹出式窗口里的证书警告现在也有能用的“仍然访问此网站”，和标签页里一样。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#856](https://github.com/ZigaoWang/zigzag/issues/856))
- “安装为 App”现在只会从网站图标可以来自的地方获取 App 的清单和图标，网上的页面不能再把它们指向这台 Mac 或它所在网络里的设备。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#886](https://github.com/ZigaoWang/zigzag/issues/886))
- 移除个人资料后，现在也会把它从 Zigzag 为更新保留的备份中清除。如果其中某个备份无法更改，移除会保持待完成状态，Zigzag 会在下次启动时再试。以前，该个人资料的页面和历史记录可能会留在这些备份里。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#842](https://github.com/ZigaoWang/zigzag/issues/842))
- 从 Safari 导出的 zip 导入数据时，不再使用单独的解压工具。Zigzag 会自己解压，并拒绝包含链接、文件夹以外的文件，或内容远超一份导出的 zip，所以有问题的 zip 不会塞满磁盘，也读不到别处的文件。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#824](https://github.com/ZigaoWang/zigzag/issues/824))
- 恢复含有损坏条目的 Zigzag 备份时，现在会恢复其余所有内容，并说明有些条目被跳过了。以前，只要有一个坏条目，整个备份就读不出来。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#838](https://github.com/ZigaoWang/zigzag/issues/838))
- 截取元素现在会像截取整页一样，把元素限制在四十屏以内，所以带有超大元素的页面不会再让 Zigzag 卡住或耗尽内存。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#827](https://github.com/ZigaoWang/zigzag/issues/827))
- 从无痕窗口打开的历史记录现在会在普通窗口中打开，和书签、归档、设置一样。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#859](https://github.com/ZigaoWang/zigzag/issues/859))
- 在历史记录、书签和归档页面上，包含 %TITLE% 这类占位符的名称或标签现在会按原样显示。以前，Zigzag 可能会在那里放入页面的一部分。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#907](https://github.com/ZigaoWang/zigzag/issues/907))
- 恢复备份时，空间图片和图标现在会像网站图标一样，在沙盒化的图片助手中读取，绝不在 Zigzag 本身中读取。助手不读取的图片会被略过，导入窗口会说明有些条目被跳过了。一个备份最多恢复 500 张空间图片（每张不超过 32 MB）和 5,000 个图标（每个不超过 1 MB）。 ([#823](https://github.com/ZigaoWang/zigzag/issues/823))
- 超过 512 MB 的 .xpi 文件现在会在读取前被拒绝，和 .crx 文件一样；安装扩展时也不再在内存中保留整个包的额外副本，也不会在解压前就按包内文件声称的大小预留空间。 ([#831](https://github.com/ZigaoWang/zigzag/issues/831))
- 退出全屏后，网页不能再自己回到全屏，也不能反复切换：和 Chrome、Safari 一样，每次点按或按键只让网页进入一次全屏。([#943](https://github.com/ZigaoWang/zigzag/issues/943))
- 固定的文件夹层层嵌套几千层时（恢复的备份或同步可能带来这种情况），Zigzag 在启动、开启同步、同步、在侧边栏拖动和导出数据时不再崩溃或卡住。嵌套这么深的书签文件夹也能正常打开和导出。 ([#941](https://github.com/ZigaoWang/zigzag/issues/941))
- 在全屏（⌃⌘F）的窗口里，按 Esc 关闭网站自己的菜单（比如 Reddit 的）时，窗口不再同时退出全屏，与 Safari 和 Chrome 一致。铺满屏幕的视频或页面仍可按 Esc 退出。感谢 [Lakeland97](https://github.com/Lakeland97)。([#942](https://github.com/ZigaoWang/zigzag/issues/942))
- 在刷新率高于 60 Hz 的屏幕上，仍按屏幕完整刷新率绘制、却对点击反应很慢的网页（比如 160 Hz 屏幕上 YouTube 的视频页），现在点几下或按几下键后会被限制在 60 fps 左右，播放、暂停和进度条能立刻响应。之前 Zigzag 只看网页绘制得多频繁，这类网页从来不显得慢。限制后反应并没有变快的网页会回到完整刷新率。 感谢 [Dream-zhc](https://github.com/Dream-zhc) 的反馈。 ([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- 从 Arc 导入时，如果读不了它的历史记录，现在会说出来，并提供“再试一次”。以前不会带过来任何历史记录，也不提示。
- iCloud 储存空间满了时，设置里现在会一直显示储存空间已满。以前可能会变成“无法连接 iCloud”，让人去查网络而不是储存空间。
- 在从屏幕边缘拉出的侧边栏里，视频正在画中画播放的标签页，不会再把页面拉到侧边栏旁边。以前拉过去会让页面和浮动的视频一起坏掉，要把两者都关掉重开才行。 感谢 [Lakeland97](https://github.com/Lakeland97) 的反馈。 ([#985](https://github.com/ZigaoWang/zigzag/issues/985))
- 用 Esc 或点按卡片旁边来关闭从屏幕边缘拉出的侧边栏时，键盘会回到面板出现前在用的应用，而不是把浏览器窗口带到前面。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#988](https://github.com/ZigaoWang/zigzag/issues/988))
- 开启“双指捏合以显示所有标签页”时，在页面上不使用捏合的部分（比如地图上的搜索框）捏合，现在会显示所有标签页。会随捏合缩放的地图仍会自己保留捏合。感谢 [Lakeland97](https://github.com/Lakeland97)。([#986](https://github.com/ZigaoWang/zigzag/issues/986))
- 点进从屏幕边缘拉出的侧边栏旁边的页面后，按 ⌘T 会像在侧边栏里按 ⌘T 一样，在屏幕上打开命令栏，而不是把浏览器窗口连同它自己的命令栏带到前面。页面会收回去。感谢 [Lakeland97](https://github.com/Lakeland97) 的反馈。 ([#991](https://github.com/ZigaoWang/zigzag/issues/991))
- “在 Zigzag Mini 中打开区块”现在只显示选中的部分，不再露出周围的页面；页面移动这部分或自己滚动时，也会让它保持可见。比窗口高的部分从顶部开始显示。感谢 [Lakeland97](https://github.com/Lakeland97)。([#784](https://github.com/ZigaoWang/zigzag/issues/784))
- 个人资料的安全 DNS 服务器连不上时，网页现在几秒内就会显示失败，不再等约 30 秒；错误页会说明这一点，写出服务器名称，并指向“设置 › 网络”。 ([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 在“设置 › 网络”或由扩展设置了代理时，Zigzag 在自带查看器中打开的 PDF 现在会通过该代理获取；个人资料的手动代理或控制它的扩展的代理现在也用于搜索建议、实时文件夹、通知图片、站点搜索说明和扩展安装，不再从你的真实地址发出。 ([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 设置 › 快捷键 现在会列出 书签 › 将页面添加到书签…，可以给它设一个快捷键了；它默认没有快捷键，之前没设快捷键就不会出现在列表里。 ([#1001](https://github.com/ZigaoWang/zigzag/issues/1001))
- PDF 滚动到某些位置时，页面上的一块不会再一直模糊、闪烁；停止滚动后，屏幕上的内容都会清晰显示。 ([#1003](https://github.com/ZigaoWang/zigzag/issues/1003))
- 在触摸屏上按住侧边栏里的一行时，菜单现在开在手指旁边而不是手指下面，手指往远离菜单的方向移动，菜单就会关闭并拖起这一行，即使手指刚划过菜单也一样。之前菜单一出现，往下拖动排序时手指就会落到菜单上，这一行再也拖不动。 ([#1004](https://github.com/ZigaoWang/zigzag/issues/1004))
- 侧边栏折叠成图标时，滑到另一个空间松手后，收藏下面的图标不会再跳动：每个空间滑进来时，收藏下面的分隔线和间距就是落定后的位置。 ([#1005](https://github.com/ZigaoWang/zigzag/issues/1005))
- 1.0 之前添加的 Raindrop.io，弹出窗口不再是一片空白。当时添加的扩展现在用和 Chrome 相同的地址访问自己的服务器，只认 Chrome 版的服务器也会正常响应。 ([#1011](https://github.com/ZigaoWang/zigzag/issues/1011))
- 侧边栏的收藏夹和列表，以及一些面板和弹出表单，现在使用 Zigzag 自己的细滚动条，而不是系统标准滚动条。 ([#1007](https://github.com/ZigaoWang/zigzag/issues/1007))
- 开启“从屏幕边缘拉出边栏”后，停在没有打开的已固定标签页上，现在会像休眠的标签页一样，在边栏旁弹出它的卡片，不会载入页面。点按卡片就在那里载入页面；“在 Zigzag 中打开”会在浏览器中打开这个已固定标签页。关掉后标签页保持原样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#1014](https://github.com/ZigaoWang/zigzag/issues/1014))
- 全屏时，页面自己用了 Esc（比如关闭 Reddit 的预览面板），不再退出全屏。页面的回应可能在松开按键之后才到，浏览器会把它当成普通的 Esc。 ([#1013](https://github.com/ZigaoWang/zigzag/issues/1013))
- 开启“从屏幕边缘拉出边栏”后，显示在边栏旁的页面不再自己把 Zigzag 和浏览器窗口带到最前，比如它的视频要求返回，或它要求确认离开时。只有点击或你选的操作才会这样做。 ([#1015](https://github.com/ZigaoWang/zigzag/issues/1015))
- 开启“从屏幕边缘拉出边栏”后，关闭页面正显示在边栏旁的标签页，页面现在会收回去；停在标签页正在关闭的那一行上，也不再弹出页面。以前页面会一直留着，把已关闭的标签页显示成休眠。 ([#1012](https://github.com/ZigaoWang/zigzag/issues/1012))
- 在 YouTube、Instagram 这类视频页面上，点击不会再丢失，点击之后视频也不会再停顿一下。Zigzag 给繁忙页面降帧率时会把页面隐藏一瞬间，视频因此暂停，点击也会丢失。现在正在播放视频的页面只会在视频停下、离开这个标签页或页面重新加载时才改变帧率。页面中嵌入的视频也一样。 ([#1019](https://github.com/ZigaoWang/zigzag/issues/1019))
- 在已固定或收藏里的分屏浏览的菜单中，每一项现在都作用于你点的那个页面：“从分屏浏览中移除”会移出那个页面（以前移出的是第一个），“重新命名”“更改图标”和“将标签页静音”对每个页面都可用。收藏的菜单现在也有“从分屏浏览中移除”和“移到已固定”，“分开标签页”在各处都显示快捷键。在方块的某个页面上点中键，只会卸载那个页面。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 在收藏上时，命令栏现在也和菜单栏一样提供“移到标签页”。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- “移到空间”在标签页的菜单里现在和已固定标签页的菜单里名称相同、位置相同。“移到”子菜单没有了：“将标签页移到新窗口”和“在 Zigzag Mini 中打开”直接放在标签页的菜单里。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 在分屏浏览上时，命令栏现在和菜单栏一样显示“固定分屏浏览”和“取消固定分屏浏览”。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 现在可以用 ⌘Z 撤销“上下堆叠”和“左右并排”，以及“从已固定标签页中分离”和“从收藏中分离”。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 在已固定方块旁边打开的标签页，现在在侧边栏里保留自己的那一行。以前它会从列表里消失，直到分屏浏览结束。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 收藏里或已固定方块上的分屏浏览，现在和它的行一样，每个页面各有一个 ×：指向哪个页面，它的 × 就只卸载那个页面。以前会卸载所有页面。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 侧边栏折叠成图标时，收藏里或已固定方块上的分屏浏览现在会像标签页的分屏浏览一样，把页面上下叠放；把页面拖到方块上时，会高亮它将要放入的上半部分或下半部分。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 一次拖到收藏上的多行，现在按一次 ⌘Z 就能撤销。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 移除已固定标签页或收藏后按 ⌘Z，现在会把它原来打开的页面也照原样重新打开。以前它回来时页面是关着的。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 把页面拖到另一个个人资料的空间里的标签页、已固定标签页或收藏的中间时，现在会先询问，和“移到空间”一样，因为页面会在那里重新载入。以前不询问就直接移过去了。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- “文件 › 导出你的数据…”导出的书签文件，现在不再包含其他浏览器打不开的页面：设置、历史记录等 Zigzag 自己的页面，以及已固定的新标签页。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 在触摸屏上，书签栏里的书签和地址栏里的扩展按钮现在和按住侧边栏里的一行一样：会抬起来，菜单开在手指旁边，往远离菜单的方向移动就能拖动，滑到菜单上就能选择。之前书签不能用手指拖动，还会在手指下面弹出另一个菜单，扩展按钮的菜单则打不开。 ([#1006](https://github.com/ZigaoWang/zigzag/issues/1006))
- 唤醒的标签页、重新打开后恢复的标签页和刚打开的标签页，加载时不再显示一整页白屏。页面画出来之前会先显示它上次的画面，没有的话就显示空间自己的颜色，浅色深色都一样。打不开的页面，比如“此连接不是私密连接”或网站太久没响应，现在也铺在空间的颜色上，是 Zigzag 自己的样子，按钮和之前一样。 ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))
- 侧边栏里的“新建标签页”、空的地址栏和其他空间的圆点，在任何空间颜色上都更清楚了。 ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))
- 在 Instagram 上，从信息流打开的 Reels 暂停和播放不再比点击慢半拍。暂停视频后 Zigzag 可能会改变页面的帧率，为此把页面隐藏一瞬间，正好撞上你的下一次点击。现在播放过视频或声音的页面会一直保持帧率，直到你离开这个标签页或页面重新加载，不管视频放在页面的哪里。 ([#1019](https://github.com/ZigaoWang/zigzag/issues/1019))
- “在 Zigzag Mini 中打开区块”现在只显示你选的部分，排版和在页面上一样。缩放 Mini 或调整窗口大小时，它会等比缩放、形状不变，滚动也只在它里面进行，侧边栏里的部分也能选了。感谢 [Lakeland97](https://github.com/Lakeland97)。([#998](https://github.com/ZigaoWang/zigzag/issues/998))
- 边栏折叠成图标时，在页面上变宽的那一列旁边，页面现在总会被裁到它的边上，点了标签页或在空间之间滑动后也一样；列收回去后，点过的标签页也不会再把 × 留在页面上。那里的分屏浏览每个页面单独占一行，带着自己的图标。页面还在载入或载入不了时，这一列会有一条细边和淡淡的阴影；页面上方有开发者模式的工具栏时，窗口按钮也还留在列里。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 边栏折叠成图标时，就算 Zigzag 没收到边缘点按、菜单或滚动结束的消息，指针离开后那一列也不会再一直宽着盖在页面上，也不会再变不宽。指针不在的地方也不会再一直亮着。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 边栏里只有你正在看的页面看起来是选中的。只是已加载的收藏和固定标签页，现在到处都是同一种淡淡的底色，在任何颜色和玻璃上都比选中的卡片浅得多，以前两者几乎一样。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 只在使用麦克风或摄像头的页面（比如带音量指示的录音网站），在没有播放任何内容时，不再偶尔出现“正在播放”卡片。 ([#1041](https://github.com/ZigaoWang/zigzag/issues/1041))
- 在从屏幕边缘拉出边栏时，停在视频正在画中画播放的标签页上，现在会像休眠的标签页一样弹出它的卡片，视频继续播放。以前什么都不会出现。点按卡片会先结束画中画，再在那里显示页面；收起后，页面会回到它的标签页，画中画也可以再次开始。全屏的页面仍会留在浏览器窗口里。感谢 [Lakeland97](https://github.com/Lakeland97)。([#1017](https://github.com/ZigaoWang/zigzag/issues/1017))
- 在从屏幕边缘拉出边栏时，点按已固定标签页或收藏方块上的 ×，或用鼠标中键点按方块，现在会关闭它的页面，和窗口里的边栏一样。以前没有任何反应。感谢 [Lakeland97](https://github.com/Lakeland97) 的反馈。 ([#1031](https://github.com/ZigaoWang/zigzag/issues/1031))
- 在从屏幕边缘拉出边栏时，停在后台打开、还没看过的标签页上，不会再让 YouTube 之类的视频自动播放。现在会弹出它的卡片，点按卡片才显示页面。感谢 [Lakeland97](https://github.com/Lakeland97) 的反馈。 ([#1032](https://github.com/ZigaoWang/zigzag/issues/1032))
- 网站没有说明文件大小时，下载面板现在也会持续显示已下载多少，不再一直停在 0 字节直到结束；这样的下载也可以暂停。感谢 [danmdominguez](https://github.com/danmdominguez)。([#1040](https://github.com/ZigaoWang/zigzag/issues/1040))
- 开启“程序坞图标跟随空间”后，下载完成时图标会保持空间的颜色，不再变回普通图标；启动时恢复多个窗口，图标会直接用最前面窗口的颜色。感谢 [Lakeland97](https://github.com/Lakeland97)。([#1034](https://github.com/ZigaoWang/zigzag/issues/1034))
- 在休眠后唤醒、重新打开后恢复或复制出来的标签页里，Reddit 上的前进和后退会显示你要去的页面。以前地址变了，旧页面却一直留着，要刷新才行，因为 macOS 不会把这一步告诉这样的页面。现在如果页面一秒内什么都没画，Zigzag 会载入它，历史记录不变。 ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- 标签页不会再停在错误的页面名称上。以前在同一个网站的页面之间轻扫后，标签页可能一直显示你离开那个页面时的名称；没有标题的页面则会留着上一个页面的名称。现在会显示页面当前的名称，没有的话就用文件名或网站名。 ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- 在没有收藏的空间里，拖动侧边栏的标签页不再闪烁。以前在已固定方块的边缘附近，或地址正下方，第一个收藏的位置每动一下就打开又关上，把下面的内容推上推下。现在它只在方块上方打开，而且只在指针停在那里时打开。感谢 [farfromrefug](https://github.com/farfromrefug)。 ([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- 打开“已固定标签页显示为方块”时，拖到已固定的行之间的标签页、收藏或文件夹里的页面，会在线条显示的位置成为一行，不再跳到方块里。放在行或方块中间的左侧时，也会按那一行或那个方块的样子合在一起。感谢 [farfromrefug](https://github.com/farfromrefug)。 ([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- 在 Beta 版中，“帮助 › Zigzag 新功能”现在和更新窗口一样，先列出上一个 Beta 版之后的新内容，再显示这个版本的全部说明。以前只有全部说明。感谢 [Lakeland97](https://github.com/Lakeland97) 的反馈。 ([#1000](https://github.com/ZigaoWang/zigzag/issues/1000))
- 还在加载的页面现在有自己的卡片，用的是空间的颜色，透明玻璃下也不会透出后面的东西。如果要等一会儿，中间会出现网站的图标和名称，再过几秒会显示“载入时间比平时长”。打不开的页面也在同一张卡片上。 ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))

## [1.0.1] - 2026-12-20

### 新功能
- 按 ⌘T 或 ⌘L 后，用 ↓ 或 ↑ 移到一条搜索建议上，它的文字会填进输入框，按 Return 前可以先改，和 Safari、Chrome、Firefox 一样。回到最上面一行，或按 Esc，就恢复成你输入的内容。感谢 [Lakeland97](https://github.com/Lakeland97)。([#749](https://github.com/ZigaoWang/zigzag/issues/749))

### 修复
- 在 ⌃Tab 标签页切换器里，按住 ⌃ 时可以用方向键在标签页之间移动，和 ⌘Tab 的应用切换器一样：← 和 → 移动一张，↑ 和 ↓ 移动一行。以前 macOS 会把 ⌃← 和 ⌃→ 用来切换桌面。([#742](https://github.com/ZigaoWang/zigzag/issues/742))
- Chrome 网上应用店里扩展页面上方的提示条现在会显示完整的消息，比如这个扩展已不在应用店中。以前较长的消息会被截断，窗口窄或语言较长时截得更多。([#774](https://github.com/ZigaoWang/zigzag/issues/774))
- MetaMask 的窗口不再提示后台连接无响应。MetaMask 启动后会把自己用不到的全局对象都藏起来，连 Zigzag 给它传消息要用的那个也藏了，所以它的后台一直收不到窗口发来的消息。感谢 [ethdev279](https://github.com/ethdev279)。([#741](https://github.com/ZigaoWang/zigzag/issues/741))
- 历史记录文件暂时被占用时（比如另一个 Zigzag 还开着它），历史记录不再被清空。Zigzag 会等文件空出来；如果一直被占用，这次访问的页面会保留到退出，已保存的历史记录原样不动。以前会把整个历史记录当作已损坏移到一边，从空白重新开始。
- 正在下载、已暂停或中途停下的文件，会在名字后加上 .download 保存，比如 report.pdf.download，下载完才换回本来的名字。以前中途断掉的安装包或压缩包放在“下载”里，看起来跟下载完的一样。
- 在同一个网站上第二次建议的强密码（在另一个注册表单里，或网站拒绝了第一个之后），现在会和第一个一起保存。以前 Zigzag 会说无法保存新密码，如果你没复制下来，它就可能丢了。感谢 [fatyzzz](https://github.com/fatyzzz)。([#750](https://github.com/ZigaoWang/zigzag/pull/750))
- Zigzag 在前台闲着时，不再每秒醒来好几次检查自己有没有卡住。现在它只在有事要做时检查，卡住一秒或更久仍会像以前一样记下来。感谢 [fatyzzz](https://github.com/fatyzzz)。([#751](https://github.com/ZigaoWang/zigzag/pull/751))
- 视频在小播放器里时，它的网页只在视频播放、网页可见时才告诉 Zigzag 视频播到哪了；小播放器收进边栏时完全不告诉。以前即使视频暂停、网页看不见或小播放器收起，它也每秒告诉四次。感谢 [fatyzzz](https://github.com/fatyzzz)。([#752](https://github.com/ZigaoWang/zigzag/pull/752))
- 每五分钟的保存现在只保存上次保存后 Cookie 有变化的个人资料里那些退出时会消失的登录。以前即使什么都没变，每次都会读写所有打开的个人资料的 Cookie。感谢 [fatyzzz](https://github.com/fatyzzz)。([#753](https://github.com/ZigaoWang/zigzag/pull/753))
- 打开“深色页面”时，开很多标签页占用的 Mac 内存更少了。Zigzag 现在让所有标签页共用一份深色外观的引擎。以前每个标签页各有一份。感谢 [fatyzzz](https://github.com/fatyzzz)。([#754](https://github.com/ZigaoWang/zigzag/pull/754))
- 资料库文件里同一个收藏出现两次时（合并的 iCloud 副本或恢复的备份可能会这样），Zigzag 又能打开了，并保留第一个。以前它每次启动都会退出。感谢 [fatyzzz](https://github.com/fatyzzz)。([#755](https://github.com/ZigaoWang/zigzag/pull/755))
- 保存的设置里同一个固定的扩展出现两次时（来自旧版本或导入），Zigzag 不再退出。这个扩展现在只显示一个按钮。以前切换到下一个标签页时就会崩溃。感谢 [fatyzzz](https://github.com/fatyzzz)。([#756](https://github.com/ZigaoWang/zigzag/pull/756))
- 从损坏的 Firefox 个人资料导入密码时，Zigzag 不再退出或卡住。以前读取损坏的密钥文件或已存密码文件时可能会让 Zigzag 崩溃；现在它会在损坏的地方停下。感谢 [fatyzzz](https://github.com/fatyzzz)。([#757](https://github.com/ZigaoWang/zigzag/pull/757))
- 书签很多时，在命令栏里输入或在书签页面搜索更跟手了。以前每输入一个字，Zigzag 都会把所有书签复制一遍，即使只显示前几个。感谢 [fatyzzz](https://github.com/fatyzzz)。([#758](https://github.com/ZigaoWang/zigzag/pull/758))
- 在地址栏输入时，不再每按一个键都从设置里重新读取所有网站搜索。以前每次按键 Zigzag 要解码好几遍；现在它会记住，只在你改了某一项时才重新读取。感谢 [fatyzzz](https://github.com/fatyzzz)。([#759](https://github.com/ZigaoWang/zigzag/pull/759))
- 在长网页上用查找栏输入时，不再每打一个字就卡一下。以前为了标出匹配项，每打一个字都要把整个网页重新读一遍；现在只读一次，网页变了才重新读。感谢 [fatyzzz](https://github.com/fatyzzz)。([#760](https://github.com/ZigaoWang/zigzag/pull/760))
- 在边栏里一次选中很多标签页（比如用 ⌘A 全选）不再拖慢边栏。以前每个选中的行都要在整个列表里重新找自己，标签页一多，每次选中和列表的每次变化都会更慢。感谢 [fatyzzz](https://github.com/fatyzzz)。([#761](https://github.com/ZigaoWang/zigzag/pull/761))
- 没有标签页在等你回答问题时，Zigzag 每次排版窗口做的事更少了，标签页很多的窗口也更流畅。以前即使没有要显示的，每次排版也要查看每个标签页的所有窗格。感谢 [fatyzzz](https://github.com/fatyzzz)。([#762](https://github.com/ZigaoWang/zigzag/pull/762))
- 大 PDF 让 Zigzag 的 PDF 查看器出错或打开太久时，Zigzag 不再卡住一秒或更久。以前它会在窗口等待时读完整个文件来记住它；现在改在后台读取。感谢 [fatyzzz](https://github.com/fatyzzz)。([#763](https://github.com/ZigaoWang/zigzag/pull/763))
- 使用会读取书签的扩展（比如书签管理器）时，即使有几千个书签，添加、移动或重命名书签也不再让 Zigzag 停顿。以前为了告诉扩展哪里变了，每个书签都要把所有书签再过一遍。感谢 [fatyzzz](https://github.com/fatyzzz)。([#764](https://github.com/ZigaoWang/zigzag/pull/764))
- 历史记录很长时，打开“历史记录”菜单不再让 Zigzag 卡一下。以前每次打开菜单都在主线程上整理这一周的访问记录；现在改在后台进行，窗口照常可用。感谢 [fatyzzz](https://github.com/fatyzzz)。([#765](https://github.com/ZigaoWang/zigzag/pull/765))
- 在有很多固定页面和文件夹的空间里（比如从 Arc 大量导入后），固定、移动或移除固定页面不再让 Zigzag 停顿片刻，启动时空间也打开得更快。以前每次改动都要拿每个页面和每个文件夹逐一比对。感谢 [fatyzzz](https://github.com/fatyzzz)。([#766](https://github.com/ZigaoWang/zigzag/pull/766))
- 开着很多标签页时，在命令栏里输入更跟手了。以前为了找已经打开你输入内容的标签页，每按一个键都要重新读取所有打开的标签页的地址；现在只在某个标签页的网页变了以后才重新读它的。感谢 [fatyzzz](https://github.com/fatyzzz)。([#767](https://github.com/ZigaoWang/zigzag/pull/767))
- 开着几百个标签页时，边栏重绘不再停顿。以前每画一行都要把所有标签页找一遍，等待时间随标签页数量的平方增长。感谢 [fatyzzz](https://github.com/fatyzzz)。([#768](https://github.com/ZigaoWang/zigzag/pull/768))
- 在没在看的标签页里，已翻译的网页不再持续翻译它新增或改动的文字（比如实时动态）。期间新来的内容会在你回到这个标签页时翻译。以前内容一直在变的网页会让翻译在后台一直运行。感谢 [fatyzzz](https://github.com/fatyzzz)。([#769](https://github.com/ZigaoWang/zigzag/pull/769))
- 关闭了在页面间轻扫（在 Zigzag 设置或 Mac 设置里）时，Zigzag 不再在你滚动、点按或载入网页后为后退或前进的轻扫给网页拍照。以前即使轻扫永远不会显示，它也一直在拍。重新打开轻扫后，拍照会马上恢复。感谢 [fatyzzz](https://github.com/fatyzzz)。([#770](https://github.com/ZigaoWang/zigzag/pull/770))
- 开着很多标签页时，Zigzag 不再在标签页开着的整段时间里，把每个标签页网页的全尺寸画面留在内存里。你最近离开的那些标签页会把画面留着随时可用，最多约 12 屏；更早的只留一份压缩的副本，回到这样的标签页时，网页出来前会先短暂显示网页的颜色。以前在 Retina 显示屏上，看过的每个标签页约占 16 MB，一百个标签页的画面就超过 1.5 GB。感谢 [fatyzzz](https://github.com/fatyzzz)。([#772](https://github.com/ZigaoWang/zigzag/issues/772))
- 在地址栏、命令栏、查找栏或重命名时输入过之后，在页面上按 ⌘Z 不会再让 Zigzag 退出。离开输入框后，它的输入会从窗口的撤销里去掉，⌘Z 会像以前一样撤销你在边栏里的上一次改动。以前它可能会把旧的输入重放到已经变了的文字上，导致崩溃。 ([#786](https://github.com/ZigaoWang/zigzag/issues/786))
- ZeroOmega（Proxy SwitchyOmega 3）在重启 Zigzag 后不再丢失代理配置。它添加的一个菜单项写了 ftp:// 页面，WebKit 不认，这个报错让 ZeroOmega 把设置重置了。现在 Zigzag 会去掉 WebKit 不认的规则再创建菜单项，对所有扩展都生效，以前只对 Firefox 附加组件生效。感谢 [chiimagnus](https://github.com/chiimagnus)。([#788](https://github.com/ZigaoWang/zigzag/issues/788))
- 首次 iCloud 同步时，iCloud 里已有的文件夹和这台 Mac 上同一位置同名的另一个文件夹不会再被混在一起：两个都会保留，iCloud 里的那个保持 iCloud 中的样子，每次结果都一样。([#962](https://github.com/ZigaoWang/zigzag/issues/962))
- 菜单开着停一会儿再选“在新标签页中打开图像”或“在新标签页中打开视频”，也能打开标签页了，比如 Outlook 里的联系人照片。之前被弹出式窗口拦截挡住了。 ([#968](https://github.com/ZigaoWang/zigzag/issues/968))
- 从 Arc 导入时，在 Arc 里名称为空的已固定标签页现在会用页面自己的标题。以前导入后没有名称。
- 再次从 Arc 导入时，Arc 里两个同名的空间现在会各自合并到自己的空间。以前两个都合并到第一个，第二个的已固定标签页也被加到了那里。
- 导入很大的 Arc 资料时，读取 Arc 的侧边栏不再让 Zigzag 卡住：现在会先在后台读取这个文件。
- 从装了但从没登录过的 Arc 导入时，现在会说 Arc 还没有在这台 Mac 上保存任何空间，请先打开 Arc 并登录，而不是只说读不了它的空间。

## [1.0.0] - 2026-12-12

文件可在标签页中打开，从 Markdown 和代码到 Word 和 Pages 文稿，通行密钥也会显示在登录栏下方。书签自成一个书签库，还有可选的书签栏；网站搜索会记住你搜索过的网站。与 iCloud 同步现在可以包括打开的标签页和扩展，AI 应用可以只获得你交给它们的标签页。小播放器可以停靠到边栏，切换标签页不再等待页面绘制，轻扫、网站控制、设置和 Zigzag 的各个面板更加沉稳，处处对齐。

### 新功能
- “打开”的文件类型可以把文件保存在临时文件中：那是系统临时文件夹里 Zigzag 自己的文件夹，macOS 会清空它。下载文件夹会按“将下载存储到”保存文件，“其他文件夹”则保存到规则自己的文件夹。仍在下载的文件可以在下载面板中点一下，完成后打开。感谢 [Lakeland97](https://github.com/Lakeland97)。([#612](https://github.com/ZigaoWang/zigzag/issues/612))
- 在“网站设置”里阻止某项权限后，现在会立即作用于这个网站已打开的网页，无需重新载入：摄像头和麦克风会停止，位置会停止更新，WebRTC 通话会关闭，通知也会移除。重新允许位置后，已打开的网页也能直接使用；刚允许的权限会用一行提示告诉你在哪里更改。感谢 [Lakeland97](https://github.com/Lakeland97)。([#545](https://github.com/ZigaoWang/zigzag/issues/545))
- WebRTC 现在和其他权限一样询问，提供“不允许”“允许”和“记住”，它在“网站设置”里的一行也有“询问”“允许”和“阻止”。不勾选“记住”而允许时，只对那个标签页有效。感谢 [Lakeland97](https://github.com/Lakeland97)。([#545](https://github.com/ZigaoWang/zigzag/issues/545))
- 地址栏会为网页正在使用的每个设备（摄像头和麦克风）各显示一个按钮：点按可以在不结束通话的情况下将它静音或重新打开，右键点按可以停止它或为网站记住选择。网页正在使用其中任意一个的标签页，会在标题后面显示一个橙色圆点。感谢 [Lakeland97](https://github.com/Lakeland97)。([#557](https://github.com/ZigaoWang/zigzag/issues/557))
- 网站提供上一个和下一个时，小播放器会显示“上一个视频”和“下一个视频”，就像 YouTube 播放列表那样，不用回到网页就能接着看。([#565](https://github.com/ZigaoWang/zigzag/issues/565))
- Markdown 文件会像网页一样在标签页中以排版好的样式打开：可以是你 Mac 上的 .md 文件，也可以是网站以 Markdown 发送、或在 .md 地址以纯文本发送的文件。表格、任务列表和代码的显示和 GitHub 上一样，文件旁边的链接和图片都能用，点按顶部的“源文本”会显示纯文本。分屏浏览、查找、缩放、打印和阅读器都可以使用，文件里的任何内容都无法运行。([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- Word、Excel、PowerPoint、Pages、Numbers、Keynote 和 RTF 文稿会以只读方式在标签页中打开，使用 macOS 自带的快速查看，顶部显示文件名、“在 App 中打开”，以及“在‘访达’中显示”或“下载”。来自网站的文稿会带着你的登录状态获取并直接显示，不用先存到“下载”；以附件发送的文稿仍和以前一样下载。Mac 上的文件夹会显示为一个清爽的文件列表，点按列标题即可按名称、种类、大小或日期排序，隐藏文件可通过“显示隐藏文件”查看；点按文件就会在标签页中打开。([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 文本、代码、JSON 和 CSV 文件现在也会像网页一样在标签页中打开。代码和纯文本带有行号，常用语言会有淡淡的配色，还有“自动换行”开关；JSON 显示为可以折叠的树，CSV 和 TSV 显示为表格，滚动时表头会留在顶部。点按顶部的“原始”会按原样显示文件。网站发送的纯文本、JSON 和 CSV 也会这样打开，以下载方式发送的文件仍会下载。([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 和 Safari 一样，在支持通行密钥的网站上，Mac 上存储的通行密钥会显示在登录框下方：选一个，用触控 ID 登录。只有当你在那里选择“使用存储的通行密钥”，或在“设置 › 密码”中点按“允许”时，Zigzag 才会向 macOS 请求访问权限，之后它会列在“系统设置 › 隐私与安全性”中，你可以在那里更改。([#559](https://github.com/ZigaoWang/zigzag/issues/559))
- “设置 › 搜索”中的“网站搜索”列出了可以在地址栏输入关键词后按下 Tab 键搜索的网站，比如 yt 搜索 YouTube，而且会记住你搜索过的网站：在网站自己的搜索框里搜索一次，之后在地址栏输入它的名字再按 Tab 键，就会在这个网站里搜索。点按任意网站，包括 Zigzag 自带的，即可编辑或关闭；每个网站的编辑表单和右键菜单里都有“删除”，删除的内置网站可以用“内置”下的“恢复 Zigzag 自带的网站”找回。要添加网站，在网站上随便搜索点什么，然后粘贴结果页的地址。无痕窗口里不会记住任何网站；你的网站会和其他设置一起同步和备份。 ([#583](https://github.com/ZigaoWang/zigzag/issues/583), [#710](https://github.com/ZigaoWang/zigzag/issues/710))
- “设置 › 通用 › 与 iCloud 同步”下新增“同步详情”：按种类列出 iCloud 中的内容、上次同步的时间、等待发送的更改数量、iCloud 拒绝的更改，以及“立即同步”。“帮助 › 报告问题”的末尾附上最近 200 步同步记录，带有时间和记录种类，从不包含网址或标题。
- 在“设置” › “通用”的“与 iCloud 同步”下，可以用各自的开关选择同步什么：和以前一样的空间和已固定标签页、收藏和设置，现在还有打开的标签页和扩展。打开“打开的标签页”后，每个空间在你所有的 Mac 上都有相同的标签页，你关闭的标签页会在所有地方关闭。打开“扩展”后，你添加的扩展会在其他 Mac 上推荐添加，但不经你同意绝不会添加。两者一开始都是关闭的。 ([#595](https://github.com/ZigaoWang/zigzag/issues/595))
- 扩展可以在个别网站上关闭，在其他网站上照常开启。选择“在所有网站上”或“点按时”时，“设置 › 扩展”会列出它的“排除的网站”，地址旁的“网站访问权限”菜单也能把它在当前网站上关闭。网站包括它的子域名，所以 youtube.com 也包括 music.youtube.com；从高耗电提醒里关闭过的网站也会列在这里。感谢 [Lakeland97](https://github.com/Lakeland97)。([#603](https://github.com/ZigaoWang/zigzag/issues/603), [#610](https://github.com/ZigaoWang/zigzag/pull/610))
- “设置 › 扩展”里的“来自这台 Mac 上的 App”现在也会列出 App 自带的 Safari 网页扩展，比如 StopTheMadness Pro 里的那个，和它们的 Chrome 扩展放在一起，每一项都写明是给哪个浏览器用的、来自哪个 App。Safari 扩展直接在 App 里读取，从不复制，所以 App 更新时它也跟着更新；需要 Safari 本身的部分可能用不了。感谢 [Lakeland97](https://github.com/Lakeland97)。([#604](https://github.com/ZigaoWang/zigzag/issues/604), [#605](https://github.com/ZigaoWang/zigzag/pull/605))
- AI 应用在后台工作时，边栏底部的空间切换器末尾会出现它们空间的指针按键。点按它，或者从你的最后一个空间继续轻扫，它们的窗口就会出现在你的窗口的位置。关闭它们的窗口只会隐藏它，现在也会这样写明：它的关闭按钮和“文件 › 关闭窗口”显示为“隐藏”，它们的标签页会保留。 ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- AI 应用可以只拿到你交给它们的标签页。在“设置 › 自动化”的“AI 应用可以使用”中选择“仅限你交给它们的标签页”，然后从边栏中标签页的菜单或命令栏交出标签页。应用只能看到这些标签页和它们在后台打开的标签页；交出的标签页标题后会显示一个小小的指针标记，点按它，或点按页面上方横条中的“收回”，它就重新只属于你。 ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- AI 应用在自己的窗口中工作时，可以请求使用你在某个网站的登录状态。Zigzag 会显示一张写明应用和网站的卡片，只有在你点按“允许”后，才会把该网站的 Cookie 从你选择的个人资料复制到 AI Apps 个人资料：绝不包括密码、通行密钥或其他网站，应用也永远看不到 Cookie。“设置 › 自动化”会列出你交出的登录状态，每项都可以“收回”。 ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- 文件转交规则可以在其表单的“转交文件存储到”中，把文件放在“临时文件”里，那是 macOS 会清除的临时文件夹。每条规则一开始都是下载文件夹，照旧保存。转交后的行会在下载面板中说明文件去了哪里，未能转交的文件会移到“下载”文件夹。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#589](https://github.com/ZigaoWang/zigzag/issues/589))
- “获取扩展”现在也会打开 Apple 精选的 Safari 扩展列表，在菜单里排在 Firefox 附加组件之后的第三项。它会在标签页中打开你所在地区的 App Store，从那里安装的 Safari 扩展会出现在“设置 › 扩展”的“来自这台 Mac 上的 App”中。 ([#634](https://github.com/ZigaoWang/zigzag/issues/634))
- “设置”›“扩展”里的“从文件安装…”现在也能安装 Chrome 扩展的 .crx 文件，比如自己打包的扩展或旧版本，装好后 Zigzag 不会从 Chrome 网上应用店更新它。 ([#665](https://github.com/ZigaoWang/zigzag/issues/665))
- 与固定标签页分开的书签：书签菜单、标签页的右键菜单或命令栏里的“将页面添加到书签…”可以保存页面，书签 › 显示书签（⌥⌘B）可在文件夹中整理，可选的书签栏显示在页面上方（⇧⌘B），文件 › 从其他浏览器导入… 现在会把其他浏览器的书签导入到书签，而不是一个固定标签页的空间，Arc 的空间和固定标签页仍和以前一样导入；扩展的书签 API 也改用书签。([#630](https://github.com/ZigaoWang/zigzag/issues/630))
- AI 应用在你允许后可以把 Mac 上的文件上传到网页，Zigzag 会先在标签页上询问，写明是哪个应用、哪个网站和每个文件。 ([#666](https://github.com/ZigaoWang/zigzag/issues/666))
- 转交链接或文件的规则现在会在下载面板里留下一行，用规则自己的话说明它去了哪里，重新打开 Zigzag 后这一行也还在；链接的那一行没有可以打开的东西。转交完成时，下载按钮的圆环会闪一下；如果 Zigzag 在其他 App 后面，程序坞图标会跳一下。感谢 [Lakeland97](https://github.com/Lakeland97)。([#677](https://github.com/ZigaoWang/zigzag/issues/677))
- “帮助”›“报告问题”新增“在 GitHub 上报告”，会在标签页中打开一个只填好版本和 Mac 型号的新 Issue；同时显示支持邮箱地址和“拷贝”按钮，方便邮件链接在其他浏览器的网页邮箱中打开时使用。截屏或视频可以拖进电子邮件或 Issue，报告也一样。“帮助”›“GitHub 上的 Zigzag”会在 Zigzag 标签页中打开，“关于 Zigzag”中“源代码”一行显示“在 GitHub 上加星标”。 ([#684](https://github.com/ZigaoWang/zigzag/issues/684))
- 启动后打开第一个标签页时，Zigzag 不再卡一下：深色页面用的网站修正会在启动时于后台读取。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 设置 › 标签页新增“鼠标滚轮平滑滚动”：滚轮每转一格只滚动一半的距离，并像 Firefox 那样平滑滑过去；指针下的区域和自己处理滚轮的网站照常工作。不影响触控板和妙控鼠标，默认关闭。感谢 [farfromrefug](https://github.com/farfromrefug)。([#618](https://github.com/ZigaoWang/zigzag/issues/618))
- Google Drive 和 Gmail 现在也可以在地址栏里直接搜索了：输入 drive 或 gmail 后按 Tab 键，就能搜索你的文件或邮件。感谢 [marjorie-lixo](https://github.com/marjorie-lixo)。([#710](https://github.com/ZigaoWang/zigzag/issues/710))
- “设置 › 外观”新增“深色 PDF 中的图片”：在 PDF 的深色页面上，图片可以“调暗”或以“灰度”显示，夜里明亮的图片不再刺眼。在你选择之前，图片保持原样。 ([#673](https://github.com/ZigaoWang/zigzag/issues/673))
- 把指针停在边栏里折叠的文件夹上，旁边会出现一个面板，列出文件夹里的标签页。点一下就打开，文件夹保持折叠。超过 8 个标签页的文件夹，面板顶部有筛选栏：点一下筛选栏再输入，就能按名称或地址筛选，再用方向键和 Return 选择。 ([#671](https://github.com/ZigaoWang/zigzag/issues/671))
- 小播放器可以停靠到边栏。点小播放器或正在播放那一行上的“停靠到边栏”，或者在“设置 › 标签页 › 小播放器”里选“在边栏中”，视频就停在这一行的正上方，不挡网页。再点一次这个按钮，它就重新浮起来；点它的“最小化”按钮，视频会收进这一行。边栏隐藏时它浮在外面，边栏显示后回到原位。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 打开“设置 › 标签页 › Vim 键位”后，⌃J 和 ⌃K 在 Zigzag Mini 的命令栏、⌃⌘N 打开的命令栏，以及从屏幕边缘拉出的边栏里新标签页的命令栏中，也能在列表里移动。以前只有浏览器窗口的命令栏认它们。感谢 [Laughing0900](https://github.com/Laughing0900)。([#717](https://github.com/ZigaoWang/zigzag/issues/717))
- 网站设置和“设置 › 隐私 › 网站”的“用户代理”菜单里新增“Safari（最新）”：对拒绝旧版本的网站，告诉它是最新的 Safari；Mac 上的 Safari 更新时，就用那个版本。Zigzag 告诉 Slack 是另一个 Safari 时，现在用的是最新的 Safari，不再固定为 Safari 26。感谢 [Lakeland97](https://github.com/Lakeland97)。([#719](https://github.com/ZigaoWang/zigzag/issues/719))
- 网站用一个说浏览器太旧或不受支持的页面拒绝 Zigzag 时，会弹出提示说明这一点，并提供“网站设置”，可以在那里更改用户代理。感谢 [Lakeland97](https://github.com/Lakeland97)。([#721](https://github.com/ZigaoWang/zigzag/issues/721))
- 设置 › 标签页新增“标签页闲置多久后休眠”，可选 15 分钟到 4 小时，或永不，决定没看的标签页保持唤醒多久。默认仍是 1 小时；你的 Mac 内存不足时，标签页仍会更早休眠。感谢 [xtyrrell](https://github.com/xtyrrell)。([#725](https://github.com/ZigaoWang/zigzag/issues/725))

### 更改
- 现在可以固定任意数量的扩展。地址栏显示三个，其余的收进固定按钮末尾的 » 按钮里，每个固定的扩展都只需点一下：它会列出这些扩展及其图标和标记，点一个就像点它自己的按钮一样打开，其中有扩展需要你处理时还会显示提醒圆点。未固定的扩展仍在网站设置里。固定对所有网站都有效，所以扩展菜单里的选项改为“固定到地址栏”和“从地址栏取消固定”。([#596](https://github.com/ZigaoWang/zigzag/issues/596))
- 翻译提示改为询问“要从法语翻译这个网页吗？”，不再只说网页是什么语言。
- “让 AI 应用在后台运行”现在是“设置 › 自动化”中“AI 应用可以使用”的三个选项之一：“你的所有标签页”“仅限你交给它们的标签页”或“它们自己的窗口，在后台运行”。原来的设置会保留；第一次打开 AI 应用时从“仅限你交给它们的标签页”开始。 ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- 空间编辑器不再跳来跳去：色轮和“明暗”一直都在，“效果”下面不再折叠任何选项，暂时用不上的控件会变淡而不是藏起来。滑块现在是“明暗”“透明度”和“纹理”，空白页的图片有了单独的“背景”一行，“使用默认颜色”变成了最下面的按钮。
- “入门”的样子和 Zigzag 其他地方一致了：卡片用平常的字号和按键样式，始终完整显示在屏幕上，位于页面中间，每一步宽度不变，四周边距一样宽，圆角跟里面的按键和按钮贴合。每一步都显示步骤编号和“跳过”按钮，旁边的 × 会先询问再结束导览，误点也不会让导览消失：点“继续”回到这一步，点“结束导览”就结束。圈出点按位置的圆环四边间距一致、圆角相同，不再发光，也不再忽明忽暗。
- 网站设置更短了，只显示最常改的内容：页面操作排成一行，下面是缩放、广告拦截、深色网页和权限，每个开关只占一行。网站请求过的权限，比如通知或摄像头，都在权限页面里，权限一行会计入它们。“标签页保持唤醒”“用户代理”“全屏时留在窗口内”“这台 Mac 上的 App”“打开于”和兼容模式都在面板里的“此网站的更多设置”页，兼容模式对该网站开启时也会显示在第一页。连接状态是网站名下面的一行小字，指针移上去会变亮并出现箭头；深色网页的选项是一个小菜单，显示“自动”而不是“跟随设置”。扩展放在最后，已固定的排在前面，位于“扩展”标题下，“管理”在标题右端。浅色模式下关闭的开关更容易看清，用手指打开面板时行会更高，截图卡片的 × 是圆的，整页截图会完全淡入卡片。 ([#384](https://github.com/ZigaoWang/zigzag/issues/384), [#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 在标签页中打开的文件看起来像同一个 Mac App。每种格式顶部都是同一条栏：文件的图标和名称、带 App 图标的“在某 App 中打开”、“在访达中显示”，以及适用时的“换行”和“预览”/“原始”。Word 等文稿在“预览”那样的灰色背景上铺满标签页，代码用 SF Mono 和 Xcode 的配色显示，换行的行从缩进处开始，CSV 像一张简洁的 Numbers 表格，边栏中文件的标签页显示它在访达里的图标，PDF 也一样。([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 菜单栏更简洁了：“文件”和“显示”只留下每天都会用到的项目，浏览和整理标签页、空间和分屏浏览的项目各有一个子菜单，和“开发者”一起放在“显示”中。“复制标签页”“将标签页移到新窗口”和“让页面休眠”现在位于“显示 › 标签页”。所有快捷键照常可用，“设置 › 快捷键”会连同子菜单列出每一个，例如“标签页 › 嵌套标签页”。 ([#585](https://github.com/ZigaoWang/zigzag/issues/585))
- 下载完成时，下载面板会从“下载”按钮弹出，只显示刚下载的文件，其余的在“显示所有下载”中，几秒后自动收起。自己打开时，最新的排在最上面：列出最近一小时的下载和仍在进行的下载，更早的在“显示所有下载”中。 ([#586](https://github.com/ZigaoWang/zigzag/issues/586))
- 没有打开标签页的窗口现在显示 Zigzag 自己的一个页面，和历史记录、设置一样：空间的颜色或图片，加上 ZIGZAG 字标，浅色和深色下都是一打开就在。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#555](https://github.com/ZigaoWang/zigzag/issues/555), [#562](https://github.com/ZigaoWang/zigzag/pull/562))
- 从屏幕边缘拉出的边栏里，新标签页和 ⌘T 会在你所在的屏幕上、边栏旁边打开命令栏，而不是把浏览器窗口带到前面。选中的结果照常在窗口里打开，按 Esc 会关掉命令栏，边栏仍然留着。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#560](https://github.com/ZigaoWang/zigzag/issues/560), [#598](https://github.com/ZigaoWang/zigzag/pull/598))
- 历史记录、归档和设置看起来是同一个 App 了：历史记录和归档会和设置一样随窗口变浅或变深，而不只是跟随 Mac，标题栏也和设置的对齐。在设置中，可折叠的框（快捷键里的每个菜单、网站的权限）的悬停效果不会超出圆角，菜单里快捷键的按键与框边缘的距离和名称左侧的距离一致。 ([#584](https://github.com/ZigaoWang/zigzag/issues/584))
- 打开的固定标签页和收藏会有一层浅色底，没有边框也没有圈；没打开的页面保持平的，和 Safari、Chrome 一样。 ([#577](https://github.com/ZigaoWang/zigzag/issues/577))
- “帮助 › 报告问题”也会列出影响页面滚动的设置：深色网页、地址栏的位置、在页面间轻扫，以及 Zigzag 限制在每秒 60 帧左右的网站数量，和上次打开以来限制过的网站。
- 前进和后退的滑动每次看起来都一样：显示页面名称的面板固定在你开始滑动的那一侧边缘，位于页面垂直中间，大小始终不变，过长的名称以“…”截断。面板出现、前一个页面变亮的位置，正好就是松手会返回的那一点，与滑动快慢无关，页面也始终跟着手指走。快速轻扫仍然可以返回。没有画面的页面在面板显示名称时只显示它的颜色。
- AI 应用使用某个标签页时，页面顶部会出现一条横栏，用一句话说明应用正在做什么，比如正在读取页面或正在“搜索”中输入，并带有“停止”按钮；交给 AI 应用的标签页还有“收回”。它取代了原先浮在页面上的条：页面移到横栏下方，页面边缘变为当前空间的颜色，侧边栏中该标签页的行在标题后显示一个移动的小指针。应用完成、会话结束或你点按“停止”时，横栏会说明，随后消失。交给 AI 应用的标签页和它们空间的按键现在显示指针，而不是闪光。 ([#631](https://github.com/ZigaoWang/zigzag/issues/631))
- 标签页里的 Word、Excel、PowerPoint 和 RTF 文档可以像网页一样缩放：双指捏合，或按 ⌘+ 和 ⌘−，按网页的缩放档位变化，任何大小都清晰，标签页会记住每个文档的缩放。打开时适合窗口宽度，按 ⌘0 重新适合宽度，PDF 现在也是这样，PDF 的右键菜单里有“实际大小”。滚动条变细，只在滚动时出现，除非在系统设置里选了始终显示。 ([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 在标签页概览中，你刚才所在的标签页只用卡片标出，不再同时加一圈框；空白页面的卡片显示图标，不再把标题说两遍；“关闭重复的标签页”看起来是一个按钮。圆角按钮两端更平滑，通知里“撤销”旁边不再有灰色印子。
- 在文件中，代码上方的“自动换行”改为复选框，Markdown 表格与 CSV 表格样式一致，任务列表的方框用 Zigzag 自己的复选框，并与其他项目对齐。“归档”会直接说明如何打开归档，下载面板里“完成后打开”的标记不再像按钮，空的下载显示为 0 字节。
- 下载规则和文件类型的表单让每个控件从同一条边开始，开关保持平常大小，滚动时字段和说明也不会被滚动条挡住。设为“存储”的文件类型不再显示与它无关的无痕浏览窗口开关和令牌列表，表单也改名为“添加文件类型”和“编辑文件类型”。
- “设置”›“下载”用一行安静的文字说明列表为空，有文件类型或规则可测试时才显示“测试地址”。空间编辑器里的标签与 Zigzag 其他表单一致，“背景”的圆圈和“颜色”的圆圈一样大，没有可恢复的内容时，“使用默认颜色”显示为安静的文字，而不是变淡的按钮。
- “开始浏览”等空间颜色的按钮，指针移上去时会明显变亮。
- 下载面板会随着下载的增减在按钮上方伸缩，被另一条提示替换的提示会淡入新消息，Zigzag Mini 的工具栏从顶边滑入。“设置 › 外观”中的“减弱动态效果”现在也作用于历史记录和 Zigzag 的其他页面。
- 在空间之间轻扫时，两个空间的颜色会在整个边栏中左右并排显示，不再分成几条色带，“下载”按钮的圆圈也一直都在。轻扫返回或前进时，移动的页面边缘有一条细线，白色页面叠在白色页面上也能看清。
- PDF 查看器不再添加高亮和注释：它只负责显示 PDF，在预览或其他 App 里加的高亮和注释照样显示；要标注的话，用下载把文件存下来在那边改。 ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- Mac 上的 PDF 不再有下载按钮：和其他文件一样，顶部栏里有“在‘预览’中打开”和“在‘访达’中显示”。来自网页的 PDF 仍保留“下载”。 ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- 没有打开标签页的空间，其空白页现在与边栏是同一个表面：透明玻璃下是同样的透亮玻璃和颜色，磨砂或不透明的空间则是同样的颜色，整个窗口浑然一体，中间是 ZIGZAG 字标。设了图片的空间仍显示图片，隐私窗口仍是纯色页面。边栏和页面之间没有分隔线；在空间之间滑动时，整个窗口的颜色从一个空间平滑过渡到下一个，空白页的字标在原处淡入淡出。([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在页面上捏合以显示所有标签页现在是一个设置：设置 › 标签页里的“双指捏合以显示所有标签页”，默认关闭，触控板和触摸屏上用法一样。以前只有触摸屏会这样，而且一直开着。 ([#658](https://github.com/ZigaoWang/zigzag/issues/658))
- 分屏时可以把页面上方的栏收起来：在设置 › 标签页里关掉“在分屏页面上方显示栏”，每个页面就会铺到顶部，指针移到页面顶部时它的栏才会盖下来。默认和以前一样是开着的。 ([#659](https://github.com/ZigaoWang/zigzag/issues/659))
- 扩展的键盘快捷键可以改了：设置 › 快捷键里的“扩展”下列出每个扩展的命令，可以换键、去掉，或改回扩展自带的；设置 › 扩展里每个扩展的框也能直接过去。别的命令已经在用的键会被拒绝，并说明是哪个。Firefox 附加组件可以用 `commands.update` 改自己的快捷键。 ([#660](https://github.com/ZigaoWang/zigzag/issues/660))
- 在侧边栏滑动切换空间时，手指越过松手即可切换的位置，Force Touch 触控板会轻轻震一下，退回去时再震一下。([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 设置读起来更像你自己的东西的列表。“外观”“标签页”和“通用”把设置归到简单的标题下，比如“边栏”“后台标签页”和“你的数据”；空列表用一行字说明怎样添加；“空间”和“个人资料”像网站搜索一样，把每一项显示为一个方块，点按即可编辑。
- 个人资料的头像现在是个人资料颜色的人形轮廓，取代了带名称首字母的方块：在个人资料菜单和“设置 › 个人资料”中。
- 在标签页概览中，卡片上的 × 现在是一个小圆形按钮，× 更清晰，在浅色和深色网页上都容易看到，指针移到上面时会亮起。
- 小播放器的控制按钮更安静了，像 Mac 自带的画中画一样，在任何视频上都看得清：带柔和阴影的白色图标，大小和粗细一致；时间线在指针移上去时会稍微变粗；网站名只在放得下时才显示。停靠到边栏时，卡片上只留视频本身的控制按钮，和边栏的按钮一样大。正在播放那一行的标题会像标签页的一样，在按钮前渐隐，完整标题可在提示中看到。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 退出前询问的窗口现在是一张小卡片：上方是 Zigzag 的图标，下方居中显示问题和接下来会发生什么，“取消”和“退出”并排。
- 切换标签页不再等待页面绘制：标签页会立刻以你离开时的样子出现，真实页面一准备好就接替显示，在大型页面之间切换也很流畅。
- 停靠在边栏的小播放器会随视频的形状变化，从 16:9 到正方形，竖屏视频不再放在一个宽宽的黑框里。下面那一行“正在播放”成了它的标题栏，只显示网站、标题和音量；暂停、“从边栏取消停靠”和关闭只在小播放器上。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 离开一个正在有声播放视频的标签页，小播放器会马上出现，每次都是，而且一出现里面就有视频的画面，位置始终是“设置 › 标签页 › 小播放器”里选的：悬浮，或者在边栏中。只有这个设置，以及小播放器或正在播放那一行上的停靠按钮，才会改变它出现的位置：把小播放器拖到边栏上不再停靠，停靠的视频也不能再拖出去。边栏隐藏或者太矮放不下视频时，它会浮在外面，不再藏进那一行；最小化或关掉过的小播放器，下次在视频播放时离开那个标签页，还会再出现。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 网站设置中的用户代理会写明默认发送的是什么，如“默认（Safari 27.3）”；Safari 和 Safari（最新）发送的内容与之相同时不再列出。设置中也是同一个菜单。感谢 [Lakeland97](https://github.com/Lakeland97)。([#724](https://github.com/ZigaoWang/zigzag/pull/724))
- 退出前的确认框改为 macOS 提醒的大小：图标更小，文字为常规字号，图标、文字和按钮四周的留白一致。
- 截图后，图片本身会按原本的比例、以更大的尺寸出现在页面角落，并短暂显示“已拷贝”。指针移到上面会出现“拷贝”和“存储”，上方两角是“关闭”和“共享”；仍可像以前一样拖到其他 App。拖出时它是真实的文件，终端、聊天 App 和上传框也都能接收。拖出后它不再自动收起。
- 网站的提示、询问和登录面板，标题上方与按钮下方的留白一致，正文也与标题对齐。
- AI 应用请求使用你在某网站的登录状态时，卡片上关于会复制什么的说明改为正常阅读字号。
- 在空间规则面板中，“匹配”菜单与其他控件从同一边缘开始，帮助按钮紧随其后。
- 暂时不能按的主按钮（比如填好栏位前的“添加”）不再是褪色的彩色，而是浅色和深色模式下一样的普通灰色按钮。
- 在“在手机上打开”中，二维码放在一块带留白的圆角白色底板上，深色模式下不再像一块生硬的白色方块。
- 页面上方的脚本通知会把占两行的标题在图标旁居中对齐。
- 在带开关的面板里（比如“固定页面”和文件类型的面板），开关的标签不再把其他栏位和菜单从它们的标签旁推开。
- “报告问题”把发送报告的四种方式改为可点按的行，每行下方用一句话说明作用；上方关于报告内容的说明也更短了。
- “自定用户代理”面板会把整个用户代理分几行完整显示，标题旁也像其他面板一样有图标；按 Return 仍会使用它。
- 页面尺寸面板把宽度和高度并排放置，每个栏位只占尺寸所需的宽度。
- 在导入窗口中，每个浏览器的图标和名称都与上方标题对齐，只有所选行的颜色会延伸到外侧。
- 在“设置 › 下载”中，规则和文件类型的开关与更改按钮会延伸到列表边缘，“删除”在指针悬停时出现在它们前面；“规则从上往下运行”只在有两条或更多规则时显示。
- 短暂显示“已拷贝”或“已清除”的按钮在此期间保持原样，不再变灰；这时点按仍然不会有任何操作。
- “设置 › 扩展”在未安装扩展时显示居中的提示：“还没有扩展”、去哪里找、“获取扩展”，下方是“从文件安装…”。
- “设置”中空列表的那一句（比如“网站权限”下的）改用行说明那种较小的次要文字。
- “安装为 App”会立即显示网站的图标或首字母，网站自己的大图标载入后再换上，不再是空白处的载入指示。
- 脚本通知的关闭按钮在单行通知中居中，通知较长时与标题第一行对齐。
- 提示会随所选内容改变的栏位（比如规则的格式或书签的名称）也会用和其他栏位一样的浅色显示提示。
- 所有带文字的按钮不论大小都是同一种两端全圆的形状：退出确认框、新手引导、更新卡片上的“重新启动”等原本是圆角矩形的按钮也一样。

### 修复
- 地址栏设为自动隐藏时，地址栏自己归位、被窗口顶端的指针或 ⌘L 叫回来时，页面不会再在不动的指针下跳一下：页面会滚动同样的距离，你指着的东西留在原处。在页面最顶端页面仍会移动时，网站的悬停效果、指针形状和左下角的链接地址也会立刻跟上，不用等下次移动指针。感谢 [Kronight](https://github.com/Kronight)。([#645](https://github.com/ZigaoWang/zigzag/issues/645))
- Zigzag 给扩展 API 添加的常量（比如 `chrome.scripting.ExecutionWorld`）在扩展运行期间会一直保留。以前 Bitwarden 的后台在某些启动时找不到它们，还没来得及把脚本加到网页里就停下了。 ([#638](https://github.com/ZigaoWang/zigzag/issues/638))
- 设置里“下载内容存储到”的菜单像 Safari 一样，只在文件夹前显示 Finder 图标：“下载”和你选过的文件夹用 Finder 里的名字显示，然后是没有图标的“每次询问”，分隔线下面是“选取文件夹…”。以前“每次询问”和“选取文件夹…”前面是个地球图标。
- 选了语言后弹出的提示里，点“取消”会保持 Zigzag 现在的语言，菜单也会变回去；点“以后”会在下次打开 Zigzag 时切换。以前点了“取消”，下次启动还是会切换。
- 在 GitHub 这类浏览时会自己改地址的网站上，轻扫返回上一页时又会显示那一页的画面，而不只是它的名字。还没有画面的页面滑入时，图标和名字会一直留在看得到的地方；GitHub 这样的深色图标在深色的名字面板上也看得清了。 ([#625](https://github.com/ZigaoWang/zigzag/issues/625))
- 用 SingleFile 这类扩展保存的网页能下载完成了。以前保存可能停在 0 KB，扩展一直在等。([#623](https://github.com/ZigaoWang/zigzag/issues/623))
- 点按的链接要用 Mac 上没有的应用打开时，比如没装腾讯会议时的 wemeet: 链接，现在会像 Safari 一样在页面上方说明，标签页、Zigzag Mini 和已安装的应用里都是。以前点按没有任何反应。页面自己跳转到这类链接时，仍然不会显示任何内容。([#609](https://github.com/ZigaoWang/zigzag/issues/609))
- 英文网页不会再因为菜单和按钮被提示从别的语言翻译，比如 CloudKit 控制台之前被认成荷兰语。和 Safari、Chrome 一样，Zigzag 以网页声明的语言为准，只有句子够多时才根据正文判断。
- 打开“从屏幕边缘拉出边栏”后，前面是 Zigzag Mini 或已安装的应用时，推到屏幕边缘也会拉出边栏，和在其他应用上方一样。以前这时没有反应。感谢 [Lakeland97](https://github.com/Lakeland97)。([#613](https://github.com/ZigaoWang/zigzag/issues/613))
- 在 Mac 上的 Markdown 文件中，点按指向 Mac 上另一个文件的链接会打开它，用“后退”和“前进”在两者之间切换也都能再次显示。以前点按没有任何反应。([#594](https://github.com/ZigaoWang/zigzag/issues/594))
- Dark Reader 的“使用系统颜色方案”会跟随 Mac 了。扩展的弹出窗口之前跟随窗口所在空间的浅色或深色，而不是跟随 Mac，导致 Dark Reader 把深色的 Mac 当成浅色；现在它和扩展在标签页中的页面一样跟随 Mac。Dark Reader 发给网页框架的消息也能送达了。([#593](https://github.com/ZigaoWang/zigzag/issues/593))
- 网站再也无法通过网页 window 上的名称认出 Zigzag：Zigzag 用于通知、全屏、迷你播放器的“上一个”和“下一个”、通行密钥和本机回环调用的脚本，以前会在那里留下 `__zigzagNotification` 之类的名称和符号，现在一个也不留。([#591](https://github.com/ZigaoWang/zigzag/issues/591))
- 网页左下角的链接地址不再挡住对它下面链接的点按：点按会落到网页上，指针停在地址上时它会变淡。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#592](https://github.com/ZigaoWang/zigzag/issues/592), [#599](https://github.com/ZigaoWang/zigzag/pull/599))
- 加载线只在网页真正有进展时才会前进。不再回应的网站会让它停在原处，不会慢慢爬向终点；没有新内容到达时，加载线会轻轻地明暗起伏。感谢 [Lakeland97](https://github.com/Lakeland97)。 ([#548](https://github.com/ZigaoWang/zigzag/issues/548), [#575](https://github.com/ZigaoWang/zigzag/pull/575))
- 关闭标签页或标签页进入休眠时，如果 macOS 的“屏幕使用时间”在释放网页时出了问题，Zigzag 不会再偶尔退出。
- 所在磁盘未连接的已安装 App 会留在“设置 › 通用 › 已安装的 App”中，标为“所在磁盘未连接”，磁盘一接回就能再用。以前它会连同工具栏设置一起从列表中消失，直到你打开这个 App。感谢 [Lakeland97](https://github.com/Lakeland97)。([#574](https://github.com/ZigaoWang/zigzag/issues/574))
- 无法存储的下载会说明是哪个文件夹、为什么，而不只是“未完成”：“下载”所在磁盘未连接、已经不在了、不是文件夹，或是只读的。感谢 [Lakeland97](https://github.com/Lakeland97)。([#588](https://github.com/ZigaoWang/zigzag/issues/588), [#597](https://github.com/ZigaoWang/zigzag/pull/597))
- 左右滑动前进后退看起来更安静，也不会再卡住了。箭头换成了一个圆形气泡，停在页面边缘内侧，不会再在侧边栏或页面边缘被切掉，滑动时从中间慢慢填满。刚开始滑时页面跟手指一点不差。气泡填满时松开手指、Mac 却漏掉了这个动作，下次碰触控板时照样会前进或后退，不会一直停在屏幕上；后退之后马上滚动，也不会再闪一下旧页面。 ([#579](https://github.com/ZigaoWang/zigzag/issues/579))
- 在触控屏上，滑动会锁定起手的方向，和 iPad 一样：左右滑不会再让页面上下滚动，就算一根手指已经在动、另一根才落下，两指照样能前进后退。起手是上下滑的，照常滚动。 ([#581](https://github.com/ZigaoWang/zigzag/issues/581))
- 下载中途卡住时，下载面板和“下载”按钮的进度环会显示它实际到达的进度，而不是停下前四分之一秒的数值。感谢 [Lakeland97](https://github.com/Lakeland97)。([#571](https://github.com/ZigaoWang/zigzag/issues/571), [#580](https://github.com/ZigaoWang/zigzag/pull/580))
- 在另一台 Mac 移除某个文件夹或空间的同时，放进该文件夹或固定到该空间的标签页不会再在两台 Mac 上都消失，而是留在空间顶部或第一个空间里。
- 点按进从屏幕边缘调出的边栏旁的网页后，菜单栏里的标签页和空间命令（比如“下一个标签页”）会作用于它所在窗口的标签页，和这些命令的快捷键一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#558](https://github.com/ZigaoWang/zigzag/issues/558), [#573](https://github.com/ZigaoWang/zigzag/pull/573))
- 在 120 Hz 显示器上被压到 60 fps 左右的网页，现在会在压低后再测一次；像较重的 bilibili 首页这样压低后滚动反而比满速更慢的网页，会在你停止滚动后回到满速，之后也不会再被压低。感谢 [Kronight](https://github.com/Kronight) 的反馈。([#602](https://github.com/ZigaoWang/zigzag/issues/602))
- 下载面板打开时，文件被移动或删除也会被发现，无需重新打开：该行会显示“已移动或删除”，按钮则可以重新下载。感谢 [Lakeland97](https://github.com/Lakeland97)。([#616](https://github.com/ZigaoWang/zigzag/pull/616))
- AI 应用列出你的标签页时，不再包括你在 Zigzag 中打开的文件，以及“设置”“历史记录”等 Zigzag 自己的页面：文件的地址会透露 Mac 的用户名和文件夹名称。AI 应用只能看到网站。 ([#633](https://github.com/ZigaoWang/zigzag/issues/633))
- “入门”的卡片会移到 Zigzag Mini 和空间编辑器旁边，不再被它们挡住；“跳过”每次都直接进入下一步，不会连你还没看到的那一步也跳过；鼠标移到“开始浏览”上时，它仍是空间的颜色。
- macOS 结束绘制空白空间的页面后（内存不足时可能发生），空白空间会重新显示 ZIGZAG 字标。
- 前后轻扫：在大显示器上，标签页也会保留最近六个页面的图片；网页应用不再在每次点按和滚动时为整个页面拍图；快速查看文稿和文件页面按显示的样子拍下，包括文件的栏；加载超过 10 秒的页面会一直保留图片直到页面出现；打开“减弱动态效果”时，点按不再落到离开的页面上；轻扫标记上的名称居中显示。
- 在 reddit 这类不完整载入就切换页面的网站上前进和后退时，会显示你要去的页面：轻扫的画面会一直显示到网站画好这个页面，最多一秒；在自己处理链接和历史记录的网站上，地址栏也会跟着变。 ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- Firefox 版 uBlock Origin 现在能完整启动。Zigzag 支持了 Firefox 让附加组件向网站添加脚本的方式，uBlock 用它来为每个网站应用过滤规则；对于 Zigzag 无法匹配其链接的菜单项，也会保留而不是拒绝。此前，它的后台会在启动途中停下，弹出窗口和控制面板一直是空的。感谢 [farfromrefug](https://github.com/farfromrefug)。([#629](https://github.com/ZigaoWang/zigzag/issues/629))
- 从这台 Mac 上的应用添加的密码管理器 Safari 扩展现在也算作密码管理器：Dashlane、1Password、Bitwarden 等开着时，Zigzag 会像对它们的 Chrome 扩展一样，不再填充，也不再提示保存。感谢 [Lakeland97](https://github.com/Lakeland97) 发现这个问题。([#632](https://github.com/ZigaoWang/zigzag/issues/632))
- 扩展设置的代理，现在在你关闭或移除该扩展时立即失效，即使它这次还没启动。此前，页面会一直走这个代理，直到重启 Zigzag。([#647](https://github.com/ZigaoWang/zigzag/issues/647))
- Zigzag 等待 WebKit 或 macOS 其他部分回应时的卡顿，现在会记进“帮助 › 报告问题”；一直不结束的卡顿也会在 3 秒后记下，所以强制退出的那次也在里面。以前它们被当成 Zigzag 在等事情做，没有记下。([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 开着好几个扩展时，打开、切换和载入标签页不会再让 Zigzag 每查一次扩展设置就去访问磁盘上的扩展文件夹，之前这可能让窗口卡住。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 在标签页里打开 PowerPoint 文件不再让 Zigzag 卡死：Quick Look 会在独立的进程里绘制幻灯片，显示不了的文稿也会在几秒内说明，不再留下空白标签页。([#652](https://github.com/ZigaoWang/zigzag/issues/652))
- Zigzag 在使用时于主线程上做的磁盘工作更少了：边栏不再到磁盘上重新查找已经找过的固定页面图标，空间和固定标签页在后台保存，关闭的标签页的图片在后台删除，下载面板每次更新时只检查一次每个文件，而不是好几次。下载列表和从查看器保存的 PDF 也在后台写入。([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 网站设置里的“安全连接”在所有 https 页面上都能打开证书，包括由 Service Worker 提供的网站，比如 linux.do 这类 Discourse 论坛：WebKit 没有证书时，Zigzag 会向网站获取，拿不到时会直接说明。 ([#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 指针停在网站设置等 Zigzag 面板上时，下面的收藏标题、页面链接之类的提示和悬停效果不会再透出来了。 ([#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 在发送文件较慢的网站上点击下载，下载面板会立刻显示它并写着“正在开始…”；它开始期间再点一次，会显示这个下载，而不是把文件下载两次。选了“每次询问”时，存储表单会在你点击的窗口上、在最前面打开。([#648](https://github.com/ZigaoWang/zigzag/issues/648))
- 页面忙着的时候自己进入睡眠的标签页（比如 Mac 内存不足时），现在也会保留页面的 sessionStorage，所以把登录信息放在那里的 Microsoft 365 等网站，回来时不会再要你重新登录。感谢 [retorquere](https://github.com/retorquere) 一直帮忙跟进。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 打开有很多标签页的 Zigzag 时，标签页的前进后退记录、图片和图标都在后台读取；新标签页不再到磁盘上找它不可能有的图片；命令栏里什么都没输入时的历史记录也在后台读取。会话 Cookie 和 sessionStorage 也在后台保存，退出时仍会等最后一次保存完成。([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 下载的文件名更稳了：只差大小写的两个名字，在不区分大小写的磁盘上会各有各的名字；对磁盘来说太长的名字会缩短，扩展名保留；以点开头的名字保存时去掉点，网站没法留下隐藏文件；扩展要覆盖的东西替换不了时，存在它旁边，而不是存到下载文件夹。感谢 [Lakeland97](https://github.com/Lakeland97)。([#635](https://github.com/ZigaoWang/zigzag/issues/635))
- 浅色窗口里开着深色页面时，PDF 上方的标题不再是深底深字，而是在页面周围的深色上显示浅色；PDF 工具栏的按钮间距也统一了，选中的按钮是圆的，不会挨着旁边的按钮。 ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- “此网站的更多设置”里的兼容模式在关闭时会说明什么时候用；证书页面在“正在检查…”时和拿不到证书时也显示图标，文字位置不再跳动。 ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 网站控制里的扩展网格左右都和文字对齐；拿不到证书时有“再试一次”；下载要等文件开始传来才显示暂停；设置 › 开发者里的受信任的证书为空时会显示“暂无”。 ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 设置 › 开发者里，功能标志的标题和上面各部分一样是小标题；受信任的证书旁边的按钮改为“添加服务器…”。 ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 选了“每次询问”时，取消存储表单不会再弹出空的下载面板：选好存储位置之前什么都不显示，取消的下载不留任何痕迹。 ([#661](https://github.com/ZigaoWang/zigzag/issues/661))
- 已安装 App 的窗口里，网站控制按钮现在顺着窗口的圆角，面板在它下方对齐；悬停链接时显示的地址也均匀地落在页面的圆角里。 ([#662](https://github.com/ZigaoWang/zigzag/issues/662))
- 在 MacBook Air 这类较慢的 Mac 上，在空间之间滑动更稳了：窗口静止时就会准备好左右两边的空间，滑动的第一下只需移动；滑向空白空间或从空白空间滑走时，松开手指后会立即继续，不用等切换完成。([#650](https://github.com/ZigaoWang/zigzag/issues/650))
- 在空间之间连续滑动时，每滑一次就移动一个空间，和 iPhone 上一样：上一次滑动还在落位时开始的新滑动，会从窗口当前的位置接着走，朝手指滑动的方向前进，不再弹回去。([#663](https://github.com/ZigaoWang/zigzag/issues/663))
- 在侧边栏的空白处点一下，现在会取消选中的标签页（比如 ⌘A 选中的），不会打开标签页或滚动；按 Esc、点一个标签页或切换空间也会取消。([#667](https://github.com/ZigaoWang/zigzag/issues/667))
- 导入书签时，每个文件夹里的顺序会和原浏览器或文件一致，文件夹也在原来的位置；没有名字的书签保持没有名字：书签栏里只显示图标，菜单、书签页面和命令栏里用浅色显示网址。感谢 [farfromrefug](https://github.com/farfromrefug)。([#630](https://github.com/ZigaoWang/zigzag/issues/630))
- 在 macOS 26 及以上，休眠的标签页或重启后恢复的标签页会保留其中每个网站和框架的 sessionStorage，比如它经过的 Microsoft 登录页，而不只是页面自己的，即使页面忙得来不及回应也一样，所以 Microsoft 365 这类登录不会再掉。感谢 [retorquere](https://github.com/retorquere) 一直坚持反馈。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 页面上没有匹配项时，查找栏的上下箭头会变暗；历史记录为空时，“清除历史记录”按钮无法点按。([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- 对话框左侧的低调按钮（例如“新功能”里的“所有发行说明”）现在与右侧主按钮离面板边缘一样远。“设置”›“扩展”在加载时不再显示空的“已安装”列表；“报告问题”用简单的句子说明报告里包含什么。([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- 正在播放声音的标签页，扬声器图标现在固定在侧边栏 × 的左边，画法和 × 一样，指向或选中标签页时也不会移动；长标题会在扬声器前面渐隐，不再提前断掉。感谢 [OnurrUgur](https://github.com/OnurrUgur)。([#669](https://github.com/ZigaoWang/zigzag/issues/669))
- 下载开始时，下载面板又会从下载按钮里弹出来了，选了“每次询问”点存储之后也一样，显示进度，可以直接打开、在访达中显示或取消。([#674](https://github.com/ZigaoWang/zigzag/issues/674))
- 在空间之间滑到底、手指还没松开时，收藏的样子和松手后一样：过了一半就换成下一个空间的浅色或深色，并显示你在那个空间正在看的收藏。([#682](https://github.com/ZigaoWang/zigzag/issues/682))
- 打开 设置 › 标签页 › 离开 Zigzag 时显示小播放器 后，点到别的 App 时，只要窗口还看得见（在那个 App 旁边或另一块显示器上），视频就不会再跑进小播放器。窗口被完全挡住、最小化、隐藏或切到别的桌面后才会移过去。感谢 [Lakeland97](https://github.com/Lakeland97)。([#496](https://github.com/ZigaoWang/zigzag/issues/496), [#683](https://github.com/ZigaoWang/zigzag/issues/683))
- 把标签页拖出侧边栏再拖回原位松开，它会留在原处，不会跑到上面那个标签页下面。拖动时要把标签页放到另一个下面，现在得明确往右移一整格，松手前那条线会缩进显示。([#686](https://github.com/ZigaoWang/zigzag/issues/686))
- 规则转交的链接现在会在发出时像下载一样飞向下载按钮。下载面板里转交过的文件那一行现在可以打开文件、在“访达”中显示，macOS 清掉文件后会显示“已移动或删除”。感谢 [Lakeland97](https://github.com/Lakeland97)。([#698](https://github.com/ZigaoWang/zigzag/issues/698), [#699](https://github.com/ZigaoWang/zigzag/issues/699))
- 设为“在特定网站上”的扩展现在会显示它请求了但访问不到的网站：“设置 › 扩展”在“此扩展请求的网站”下列出它们，每个都有“允许”按钮，扩展的菜单里也会显示“请求访问”。“允许”只给它在这个网站上请求的权限，不会多给。以前它在这些网站上的请求会直接失败，也看不出原因。感谢 [Lakeland97](https://github.com/Lakeland97)。([#688](https://github.com/ZigaoWang/zigzag/issues/688))
- 打开“设置 › 标签页 › Vim 键位”，并在“设置 › 快捷键”里把 ⌃J 和 ⌃K 也设给了“下一个标签页”和“上一个标签页”时，命令栏打开期间这两个键会在它的列表里移动。以前它们会在命令栏后面切换标签页。感谢 [Laughing0900](https://github.com/Laughing0900)。([#567](https://github.com/ZigaoWang/zigzag/issues/567))
- 新加的扩展现在跑在和 Chrome 一样的地址上，像 Meta 的 Muse 侧边栏这种只认 Chrome 扩展的网站也能在里面打开了。已经装好的扩展保持原来的地址和数据。([#668](https://github.com/ZigaoWang/zigzag/issues/668))
- 删除扩展时现在会和 Chrome 一样把它存的数据一起删掉，再加回来就是全新的。 ([#668](https://github.com/ZigaoWang/zigzag/issues/668))
- 删掉一份扩展还在用的个人资料后，点击、打字或下载有变化时 Zigzag 不会再退出。([#694](https://github.com/ZigaoWang/zigzag/issues/694))
- 打开 设置 › 标签页 › 离开 Zigzag 时显示小播放器 后，回到 Zigzag 时视频所在的窗口看得见但没点过（比如挡着它的 App 退出了，或另一个 Zigzag 窗口挪开了），视频和页面也会回到标签页。以前视频会留在小播放器里，窗口一直是黑的，直到点一下窗口。感谢 [Lakeland97](https://github.com/Lakeland97)。([#690](https://github.com/ZigaoWang/zigzag/issues/690))
- Zigzag 用一整天也更省内存：关掉的标签页会把页面彻底放掉，不再像以前那样每个留下一兆多；Zigzag 存的标签页和页面截图也有上限，Mac 内存紧张或 Zigzag 在后台待了一阵子时会放掉。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 切换空间、关闭标签页以及在边栏中滚动很长的标签页列表时都保持流畅：边栏会重复使用已有的行，而不是每次都新建。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 地址栏不是自动隐藏时，滚动网页让 Mac 少干不少活：栏不会藏起来，Zigzag 就不再跟着网页的每一下滚动。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 在一个浅色、一个深色的两个透明空间之间轻扫时，窗口的玻璃不再在半路突然从深灰变成浅灰：它会像上面的颜色一样，随着手指从一种过渡到另一种；切换空间时也一样。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在浅色空间和深色空间之间轻扫后松手时，边栏的按钮和地址不再以原来的样子闪一帧：它们会保持手指下的样子，直到窗口也变成这样，再从原来的状态淡入。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 网页无法通过代理打开时，错误页面会说明是哪个代理：这台 Mac 上的代理 App（如 Clash 或 Surge）及其地址，或设置它的扩展的名称。代理断开连接不会再被说成离线或地址有误，Mac 例外列表里的网站也不会算到代理头上，页面会建议检查代理 App 是否在运行，而不是关掉代理。扩展设置的代理需要密码时，现在会像 Chrome 一样询问你；扩展设置了 Zigzag 暂时无法使用的代理类型（如 SwitchyOmega 的自动切换）时，页面会写出是哪个扩展。“帮助 › 报告问题”会写明开着哪些代理。 ([#697](https://github.com/ZigaoWang/zigzag/issues/697))
- 依赖会话 Cookie 的登录（如 Microsoft 365 和 Azure DevOps）现在即使在 Zigzag 积累了许多网站的会话 Cookie 后，重启也能保持：超出为下次启动保留的上限时，留下的是网站最近设置的那些，而不再是按名称排在前面的，以前这可能把 Microsoft 的登录挤掉。“帮助 › 报告问题”现在也会写明退出时保留了什么、启动时放回了什么。感谢 [retorquere](https://github.com/retorquere)。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 在空间之间轻扫时，地址会像标签页一样跟着自己的空间一起滑动：即将到来的空间带着自己的地址，以自己的浅色或深色出现，所以地址不会闪烁、变空白或在半路切换。按钮、圆点和个人收藏留在原处，随着手指变为新空间的浅色或深色，并在标签页到位时同时完成，不会滞后。滑到之前打开过页面的空间时，轻扫不会再卡一下。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在装有 Safari 26 之前版本的 Mac 上登录 Slack，不再提示浏览器不受支持。Slack 会拒绝这些版本，所以现在 Slack 的页面会被告知 Zigzag 是 Safari 26。感谢 [Br04lkv4m](https://github.com/Br04lkv4m)。([#708](https://github.com/ZigaoWang/zigzag/issues/708))
- 在页面上按 ⌘← 和 ⌘→ 又只后退或前进一页了，之前在 GitHub 等网站上会一下走两页。自己使用这两个键的页面现在会收到它们，和 Safari 一样。感谢 [henrikbroselid](https://github.com/henrikbroselid)。([#709](https://github.com/ZigaoWang/zigzag/issues/709))
- 打开 设置 › 标签页 › 离开 Zigzag 时显示小播放器 后，完全滚出页面的视频，在你切换到其他 App 时会进入小播放器，即使窗口还看得见。还有一半看得见的话，它就留在页面里。感谢 [Lakeland97](https://github.com/Lakeland97)。([#691](https://github.com/ZigaoWang/zigzag/issues/691))
- 在欢迎窗口里，“把你的东西搬过来”在 Mac 上找不到其他浏览器时会显示“选取文件…”，用于导入密码、书签或 Safari 导出的文件；Mac 在浅色和深色之间切换时，复选框的颜色也保持正确。([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- 在空间之间轻扫后松手时不再闪烁。窗口的颜色会从手指离开时的样子接着过渡到新空间的颜色，而不是先停一下再跳过去。在一个浅色、一个深色的两个透明空间之间，玻璃不再在到位后过一会儿或下一次轻扫开始时跳变。把轻扫一直划到底、停住再抬起手指时，地址栏、按钮和空间圆点不再以原来空间的浅色或深色闪一下。滑到已休眠的标签页时，它的画面会一直保留到页面恢复，而不是先变成空白。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在深色透明空间里，把窗口或边栏拉大后，新出来的部分不再缺少磨砂效果。另外，轻扫到页面还在载入的空间后马上选择另一个标签页，第一个页面的画面不再短暂停留在上面。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 开启 iCloud 同步后，Zigzag 在你浏览时把同步状态写入磁盘的次数大大减少。macOS 曾因写入过多标记过一个 Beta 版。
- 没有打开的窗口时，从已安装的网页 App、Zigzag Mini、AppleScript 或 AI 应用在新窗口中打开链接，不会再替换掉 Zigzag 为下次保留的标签页。没有打开的窗口时，它们现在会像 ⌘N 一样，先恢复你保存的窗口。Mac 突然断电导致保存的会话没写完时，会打开 Zigzag 保留的上一份副本，而不是一个空窗口。
- 把打开的固定标签页拖到下面的标签页里，放在分屏旁边或分屏上，侧边栏里不会再在标签页上方的那条线上留下它那一行的副本。
- 窗口大小改变后再开始滑动，空白空间的 ZIGZAG 字标不再闪一下跳到旁边。另外，滑动时用点按或快捷键切换空间，页面上不再留下某个空间的画面。
- 轻扫回到并排显示两个页面的空间时，落定的一刻不再停顿一下。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在空间之间轻扫后松手时，分屏中的页面以及边栏按钮、空间圆点和收藏的颜色会继续流畅移动，不再停顿一下。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 轻扫进入或离开标签页处于分屏的空间时，页面全程并排显示，不再是其中一个被拉伸铺满窗口。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 分屏里有固定标签页、收藏或书签时，⌘Z 也跟普通标签页一样好用了：把这个页面关掉或卸载，⌘Z 能让它回到另一个页面旁边；“在分屏浏览中打开”也能撤销，页面不会还开着。
- 在 Slack 上，Zigzag 告诉它是 Safari 26，网站设置的用户代理却显示“默认”。现在这一行显示 Safari 26 和原因，设置 › 隐私 › 网站权限里也会列出，菜单里的“Zigzag 自己的”可以改为发送 Zigzag 自己的用户代理。感谢 [Lakeland97](https://github.com/Lakeland97)。([#715](https://github.com/ZigaoWang/zigzag/issues/715))
- 像 YouTube Shorts 这样的视频流，视频进入小播放器（浮动或停靠在边栏）后会停在你离开时的那一条：不会再为了显示比窗口还大的视频、或一条一条吸附的视频流里的视频而滚动网页，停靠时网页大小也不再跟着变一点点。从没有网页上方栏的标签页切回来时，网页也不会再先按另一个高度排一遍。([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 把链接转交给 aria2 这类服务的下载规则，不再发送 Zigzag 只是从地址里猜出来的文件名；以前地址里没有名字的文件会被存成 UUID 或一串哈希。像 aria2 的 out 这样只有 {filename} 的参数，在名字是猜的时候会被省略，服务就会用网站给出的名字。网站随文件发来的名字会照常传过去；只有一个令牌而且没有值的参数（比如 {referrer}）也同样会被省略；转交还在进行时再点一次的下载只会转交一次。感谢 [Lakeland97](https://github.com/Lakeland97)。([#714](https://github.com/ZigaoWang/zigzag/issues/714))
- 能听到声音的播放中视频，不管是怎么开始的、有多短，第一次离开它的标签页时就会跟到小播放器里；从链接或缩略图打开的视频不用再等到第二次。没有声音的短片、你静音的标签页里的视频，以及离开后马上回来的标签页，都不会出现小播放器。“正在播放”行上的“显示视频”会用图标表明视频去哪里（边栏还是浮动），连按两下也不会把你带离当前标签页，从屏幕边缘出来的边栏里的那一行也有它。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 在空间之间轻扫进入或离开分屏时，每个页面上方的栏全程都在；如果你关掉了栏，就一直不显示。不再是松手后栏才出现、页面往下跳一下。页面之间的缝隙也一直都在，不再在松手时合上一瞬。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 切换到无法以你离开时的样子显示的标签页（离开超过一天、之后改变过大小、已经到了别的地址，或是在后台打开的）时，也不再等待页面绘制：页面自己的颜色会先显示片刻，页面一准备好就接替显示。宽度超过 1280 点的页面现在也会以你离开时的样子出现。
- 在标签页概览中，分屏的卡片会像窗口里那样显示每个页面：页面上方有它的栏（后退、前进、重新载入和地址），页面之间的间距和圆角也一样。以前这些栏不见了。关闭“设置 › 标签页 › 在分屏页面上方显示栏”时，卡片上也没有栏。文件的卡片也会在文件上方显示它的栏。
- 扩展在收听标签页时，如果 macOS 的音频服务不再响应，扩展的捕获现在会在几秒后结束并释放 WebKit 的声音，而不是一直开着。感谢 [Lakeland97](https://github.com/Lakeland97)。([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 离开正在播放视频的标签页时（比如打开设置或滑到另一个空间），Zigzag 不会再偶尔退出。
- 朗读文字的扩展不会再在 macOS 语音服务无响应时让 Zigzag 卡住：几秒后扩展会收到朗读失败的通知，下一次朗读会换用新的语音。 ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 像 SingleFile 这样把网页存成文件的扩展，即使 Mac 很忙，也总能知道下载已经完成。
- 打开“每次询问”时，从其他 App 打开的下载链接会重新询问文件存到哪里，Zigzag Mini 不再连同存储表单一起关闭。存储表单还开着时关闭窗口，下载会被取消，不再一直等待。感谢 [sarekhamri](https://github.com/sarekhamri)。([#726](https://github.com/ZigaoWang/zigzag/issues/726))
- 只在使用麦克风或摄像头的页面（比如正在录音的语音转文字网站），在没有播放任何内容时，边栏底部不再出现带暂停和音量的“正在播放”卡片。
- 关闭“无边框页面”时，页面上方栏里的窗口按钮与页面左边缘的距离和与上边缘的一样，不再紧贴边缘。([#727](https://github.com/ZigaoWang/zigzag/issues/727))
- 打开“较短的浮动边栏”且页面上方没有地址栏时，滑出浮在页面上的边栏里会显示窗口按钮，随时都能用鼠标关闭窗口。([#728](https://github.com/ZigaoWang/zigzag/issues/728))
- “入门”卡片在每种语言下都会显示当前是第几步和全部文字，窗口很窄时也一样：一行放不下时，步数、标题和说明会占满卡片宽度、按需分成多行，按键、“跳过”和 × 放在下面。
- 轻扫到另一个空间时，地址栏的扩展按钮和阅读器在到达时就已显示，不再晚一下才冒出来；轻扫停下时侧边栏也不再微微挪动。
- 更新后的提示不再盖在入门指南上：它会等到指南完成或结束，然后出现一次。
- “入门”问“要结束导览吗？”时，按钮顺序和 Mac 对话框一样：“结束导览”在前，默认的“继续”在最后，快速点一下或按 Return 都会继续导览，按 Esc 也会继续。按钮离卡片边缘的距离和离上下边一样，窗口很窄时，问题的文字会在按钮上方换行，不再被截断。
- 打开“已固定标签页显示为方块”时，收藏在每个空间里看起来都一样。以前在固定方块多的空间里会变窄，在少的空间里又变宽。现在收藏和固定方块各按自己的数量排满一行，每行最多按“每行收藏数”。([#730](https://github.com/ZigaoWang/zigzag/issues/730))
- 同时打开“从屏幕边缘拉出边栏”和“较短的浮动边栏”时，在其他 App 上拉出的边栏和窗口里的浮动边栏一样，是屏幕高度的三分之二，上下各留六分之一。以前它占满整个屏幕高度。([#732](https://github.com/ZigaoWang/zigzag/issues/732))
- 浮动迷你播放器顶部的网站名称改成两端圆形，和 Zigzag 其他带文字的按钮一样，名称离端点也稍远一些。
- 在“设置 › 下载”中，关于规则顺序的说明改为列表下方的一行，和“你的空间”下方的一样，不再是列表里单独的一行。
- Mac 的声音服务卡住时，Zigzag 播放提示音（比如按了一个什么也不对应的快捷键）不再卡死。提示音现在在后台播放，窗口照常可用。感谢 [Lakeland97](https://github.com/Lakeland97)。([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 地址栏在页面上方时，在边栏上轻扫到另一个空间，它的页面会从地址栏下方滑入，和没有标签页的空间一样，后退、前进、地址和扩展都不会被挡住。 ([#731](https://github.com/ZigaoWang/zigzag/issues/731))
- 在空间之间轻扫后松手，落定时不再闪一下：空空间的字标不会再短暂变亮，边栏边缘也不会留下一道阴影在最后突然消失。使用透明玻璃时，边栏的玻璃在落定时也不会再短暂变得更磨砂。 ([#736](https://github.com/ZigaoWang/zigzag/issues/736))
- 用 ⇧⌘T 恢复的标签页里，Vimium、Dark Reader 等扩展又能用了。以前要关掉再重新打开才行。取消固定已固定的分组或分屏时回来的标签页也一样。([#738](https://github.com/ZigaoWang/zigzag/issues/738))
- 点一个休眠的标签页后马上按 ⌘T 或 ⌘L，页面重新载入时输入的内容仍留在输入框里。以前载入时把光标放进自己输入框的页面会把键盘抢走。([#739](https://github.com/ZigaoWang/zigzag/issues/739))
- Mac 内存紧张时，页面连接网站的过程中 Zigzag 不再卡住一秒多。之前它会读取每个网站的证书，和你选择信任的证书比对，而 macOS 的证书服务可能让它一直等；现在只读取你选择信任的网站的证书。([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- 下载面板保持同一宽度，不再随着每个下载变宽变高。长文件名在中间省略，长的状态文字最多换成三行；下载多到放不下时，列表在面板里滚动。([#740](https://github.com/ZigaoWang/zigzag/issues/740))
- 下载文件时，程序坞图标上的进度条和下载面板只生成一次每个文件的图标，不再每秒向 macOS 要好几次；“深色页面”抓取页面需要的样式表时也不再卡住窗口。在繁忙或内存紧张的 Mac 上，这两者都可能让 Zigzag 停顿片刻。 ([#716](https://github.com/ZigaoWang/zigzag/issues/716))
- 已打开的收藏上的 × 的细边，在 Zigzag 变成浅色或深色时也会跟着变。以前一直是第一次指向它时那个外观的边。
- 在“网站设置”里按住 Shift 点按百分比来输入缩放比例时，输入框会跟窗口的浅色或深色一致。以前在深色的 Mac 上用浅色空间（或反过来）时，它跟的是 Mac 的外观。
- 在刷新率高于 60 Hz 的屏幕上，播放视频或跑动画时跟不上的网页（比如 YouTube 的视频页），现在点几下或按几下键后会稳定在 60 fps 左右，播放、暂停和进度条又能立刻响应。之前 Zigzag 只在滚动时检查网页，这类网页对点击的反应会慢一秒甚至更久。跟得上的网页仍按屏幕的完整刷新率绘制，“帮助 › 报告问题”会写明每个网站被限制的原因。被限制在 60 左右的网页即使正忙，也会马上换到新的刷新率，不用等到下一页。 ([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- 在开发者模式中，在“网页尺寸”旁的尺寸里输入一个大到不能当尺寸的数字（比如 1e20），Zigzag 不再崩溃。它会变成最大的尺寸，和输入 99999 一样。感谢 [fatyzzz](https://github.com/fatyzzz)。([#743](https://github.com/ZigaoWang/zigzag/pull/743))
- 嵌套很深的 Markdown 文件（引用、列表或强调超过 64 层）现在会在标签页里以纯文本打开。以前，这样的大文件会让 Zigzag 崩溃。感谢 [fatyzzz](https://github.com/fatyzzz)。([#744](https://github.com/ZigaoWang/zigzag/pull/744))
- 有一行特别宽的 CSV 文件（比如一行 10 万个逗号），Zigzag 显示它时不再占用好几 GB 内存。表格只显示前 1,000 列并会注明，“原始”中可以看到全部。感谢 [fatyzzz](https://github.com/fatyzzz)。([#745](https://github.com/ZigaoWang/zigzag/pull/745))
- 按钮名称较长的弹窗（比如德语或俄语）会完整显示每个按钮的文字：弹窗变宽，或者按钮上下排列，主按钮在最上面，“取消”在最下面。以前按钮挤在一行里，文字会叠在一起。
- 网站本身发的是网页，但页面以纯文本到达标签页时（比如 Mac 从睡眠中唤醒后的 Microsoft Teams），现在会显示网页，而不是在带行号、“自动换行”和“原始”的文本查看器里显示它的 HTML。以前重新载入或重启后，标签页仍然停在那段文字上。 ([#748](https://github.com/ZigaoWang/zigzag/issues/748))
- 在“移除固定页面”“移除文件夹”“删除实时文件夹”或“取消固定标签页”之后按 ⌘Z，即使这期间打开或合上过文件夹、实时文件夹更新过，或有别的 Mac 同步来的更改，被移除的内容也会回到原来的位置。以前会提示空间或已固定标签页有了变化、无法撤销，固定页面就这样丢了。
- 在固定的分屏上，“移除固定页面”现在显示为“移除 2 个固定页面”，之后的提示也说移除了 2 个，因为两个页面都会被移除。以前两处都说是 1 个。
- 空间编辑器开着时用键盘切换到别的空间，编辑器会关闭，并保留你在里面做的改动。以前它会继续为你离开的空间开着，按 Esc 可能会把你已经离开的新空间删掉。
- 窗口较窄时，较宽的边栏会变窄，让网页至少留有 360 点宽；窗口再变宽时，边栏会回到你设定的宽度。以前在窄窗口里，宽边栏可能只给网页留下窄窄一条。
- 新空间总会得到一个其他空间名字里没有的编号。以前删掉一个空间后，新建的空间可能和已有的重名，比如出现第二个“空间 3”。
- 弹出式窗口现在也像标签页一样，在摄像头、麦克风、位置和屏幕共享上遵循网站设置：设为“阻止”的网站会被拒绝，设为“询问”的网站会在打开弹出式窗口的那个窗口里询问。此前弹出式窗口的页面会绕过这些设置。
- Zigzag 重新读取 iCloud 中的全部内容时，若有一项没能取回，与 iCloud 同步不会再从这台 Mac 上移除已固定标签页、收藏或空间。此前那次读取中缺少的内容都会被当作已在另一台 Mac 上移除。
- 某个 App 不再读取其浏览器扩展发来的内容时（例如卡住的密码管理器），Zigzag 不会再因此卡住。Zigzag 会在后台发送，并在等待的内容过多或该 App 发来单条超过 1 MB 的消息时结束连接，与 Chrome 一样。
- 开启“退出 Zigzag 时清除 Cookie”后，退出时没来得及清除的 Cookie 会在下次启动、任何页面载入之前清除。此前它们会留下来。
- 一次点按或按键只允许页面不经询问打开一个弹出式窗口。此前如果 WebKit 没有把它们和点按关联起来，页面可以在之后的一秒内打开任意多个。
- 启动时如果 Zigzag 无法读取存放你的空间和已固定标签页的文件，它会告诉你、保留该文件，并指向可以恢复上次更新前备份的“设置 › 通用”。此前它会一声不响地重新开始。
- 网站要求输入名称和密码时，登录表单不会再出现在没有自己网站的页面上，例如空白的弹出式窗口。在未加密的 http 上，表单会像 Safari 一样说明你的名称和密码将以未加密的方式发送。
- 有可能还没保存的更改的页面，比如正在写的邮件或评论，在链接、重新载入、⌘W、关闭窗口或退出 Zigzag 要离开它之前，会先问“要离开此页面吗？”。选“留下”，页面保持原样。以前会直接离开，不会询问。不询问的页面仍然立即关闭，睡眠中的标签页从不询问。
- 在隐私 Zigzag Mini 中缩放页面，不再为网站保存缩放比例。和隐私窗口一样，只在这个页面打开期间有效。
- 可以用键盘打开网站设置了：“显示” › “网站设置…”和命令栏里的“网站设置…”会为前面的页面打开它。
- 在设置里按 ⌘F 会跳到“查找设置”，无论键盘焦点在哪里。以前可能会在设置下面的空白页面上打开查找栏。
- 命令栏里的“设置…”会打开你输入的那一项，比如 privacy 或 shortcuts。以前总是打开“通用”。
- 英文里的数量在 1 时也写对了，比如 1 site 而不是 1 sites。
- Mac 开启了“减弱动态效果”时，“设置” › “外观”里的“减弱动态效果”显示为开启，并用一行说明原因。以前明明已经减弱了动态效果，却显示为关闭。
- 书签页面的“全部在标签页中打开”可以用 ⌘Z 一步撤销，和边栏里的固定文件夹一样。
- 为下载选择文件夹或 App 时，会以表单形式出现在所在窗口上，其他窗口照常可用。以前在关闭前会挡住所有窗口。

## [0.10.5] - 2026-12-10

### 修复
- 网站里有自己图标的部分，比如 nytimes.com/athletic 上的 The Athletic，图标只归它自己用：打开它不会再改掉这个网站其他收藏和标签页的图标，The New York Times 和 The Athletic 各自保留自己的图标。 ([#734](https://github.com/ZigaoWang/zigzag/issues/734))
- 点按在网页内完成工作的扩展的按钮时，例如 Zotero Connector 将网页存储到 Zotero，不会再同时打开该扩展的设置页面。 ([#735](https://github.com/ZigaoWang/zigzag/issues/735))
- 在页面上按 ⌘← 和 ⌘→ 又只后退或前进一页了，之前在 GitHub 等网站上会一下走两页。自己使用这两个键的页面现在会收到它们，和 Safari 一样。感谢 [henrikbroselid](https://github.com/henrikbroselid)。([#709](https://github.com/ZigaoWang/zigzag/issues/709))
- 在装有 Safari 26 之前版本的 Mac 上登录 Slack，不再提示浏览器不受支持。Slack 会拒绝这些版本，所以现在 Slack 的页面会被告知 Zigzag 是 Safari 26。感谢 [Br04lkv4m](https://github.com/Br04lkv4m)。([#708](https://github.com/ZigaoWang/zigzag/issues/708))
- 扩展设置的代理，现在在你关闭或移除该扩展时立即失效，即使它这次还没启动。此前，页面会一直走这个代理，直到重启 Zigzag。([#647](https://github.com/ZigaoWang/zigzag/issues/647))
- 扩展在收听标签页时，如果 macOS 的音频服务不再响应，扩展的捕获现在会在几秒后结束并释放 WebKit 的声音，而不是一直开着。感谢 [Lakeland97](https://github.com/Lakeland97)。([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 朗读文字的扩展不会再在 macOS 语音服务无响应时让 Zigzag 卡住：几秒后扩展会收到朗读失败的通知，下一次朗读会换用新的语音。 ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 把链接转交给 aria2 这类服务的下载规则，不再发送 Zigzag 只是从地址里猜出来的文件名；以前地址里没有名字的文件会被存成 UUID 或一串哈希。像 aria2 的 out 这样只有 {filename} 的参数，在名字是猜的时候会被省略，服务就会用网站给出的名字。网站随文件发来的名字会照常传过去；只有一个令牌而且没有值的参数（比如 {referrer}）也同样会被省略；转交还在进行时再点一次的下载只会转交一次。感谢 [Lakeland97](https://github.com/Lakeland97)。([#714](https://github.com/ZigaoWang/zigzag/issues/714))
- 关闭标签页或标签页进入休眠时，如果 macOS 的“屏幕使用时间”在释放网页时出了问题，Zigzag 不会再偶尔退出。
- Zigzag 给扩展 API 添加的常量（比如 `chrome.scripting.ExecutionWorld`）在扩展运行期间会一直保留。以前 Bitwarden 的后台在某些启动时找不到它们，还没来得及把脚本加到网页里就停下了。 ([#638](https://github.com/ZigaoWang/zigzag/issues/638))
- AI 应用列出你的标签页时，不再包括你在 Zigzag 中打开的文件，以及“设置”“历史记录”等 Zigzag 自己的页面：文件的地址会透露 Mac 的用户名和文件夹名称。AI 应用只能看到网站。 ([#633](https://github.com/ZigaoWang/zigzag/issues/633))
- 用 SingleFile 这类扩展保存的网页能下载完成了。以前保存可能停在 0 KB，扩展一直在等。([#623](https://github.com/ZigaoWang/zigzag/issues/623))

## [0.10.4] - 2026-12-06

### 修复
- 打开“深色网页”后，本来就是深色的网站，比如深色主题下的 YouTube 和 Twitch，会保持原样，不再被重复调暗；之前重复调暗会在它们的面板和视频上盖一层灰色方块。感谢 [miateo](https://github.com/miateo) 查明原因。([#712](https://github.com/ZigaoWang/zigzag/issues/712))
- 没有打开的窗口时，从已安装的网页 App、Zigzag Mini、AppleScript 或 AI 应用在新窗口中打开链接，不会再替换掉 Zigzag 为下次保留的标签页。没有打开的窗口时，它们现在会像 ⌘N 一样，先恢复你保存的窗口。
- 滑动时用点按或快捷键切换空间，页面上不再留下某个空间的画面。([#713](https://github.com/ZigaoWang/zigzag/issues/713))
- 分屏浏览里有固定标签页或收藏时，⌘Z 和普通标签页一样好用：关闭或卸载那个网页后，撤销会让它回到另一个网页旁边；撤销“在分屏浏览中打开”也不会再留下打开的网页。

## [0.10.3] - 2026-12-03

### 修复
- 其他 App 在前面时，在调度中心或 App Exposé 中点按 Zigzag 的窗口，它会立即来到前面。此前，另一个 App 的窗口会先在它上面闪现一下。([#654](https://github.com/ZigaoWang/zigzag/issues/654))
- 扩展在听某个标签页的声音时，即使 macOS 的音频服务不再响应，Zigzag 也不会再卡住：几秒后扩展的捕获会结束并说明原因，标签页照常播放。如果 macOS 不允许 Zigzag 录制声音，提示会说明在哪里打开。感谢 [Lakeland97](https://github.com/Lakeland97)。([#664](https://github.com/ZigaoWang/zigzag/issues/664))

## [0.10.2] - 2026-12-01

### 修复
- 打开标签页或重新打开关闭的标签页时，Zigzag 不再卡住转圈。之前每个新标签页都会单独启动一份 WebKit 后台组件并一直保留，所以标签页越开越慢，时间久了 Mac 上的其他 App 也可能卡住。([#653](https://github.com/ZigaoWang/zigzag/issues/653))

## [0.10.1] - 2026-11-29

0.10.0 的修复：前进后退的滑动重新变得流畅，不再卡顿、闪烁或显示空白名称；“历史记录”菜单中每个页面只显示一次。

### 修复
- 开始轻扫返回打开页面的标签页时，Zigzag 不再卡顿片刻：页面图片在拍下时就在后台绘制好，还没准备好时显示页面的颜色、图标和名称。([#619](https://github.com/ZigaoWang/zigzag/issues/619))
- 向后或向前轻扫时，不再闪现刚离开的页面，也不再显示要去页面的旧图片：图片是你上次看到的样子，并一直显示到那一页在你离开的位置绘制完成。([#621](https://github.com/ZigaoWang/zigzag/issues/621))
- 轻扫时显示页面名称的面板在名称较长时不再是空的，而是截短显示。
- 一次轻扫中越过返回的位置、退回去再越过时，每次都会显示页面名称并让上一页变亮，不再只有第一次才有。
- “历史记录”菜单每天每个页面只列一次，显示标题和图标，跳过重定向和登录页面，不会再满屏同一个无标题网站。每天的列表末尾有“显示历史记录”，菜单打开时也不再等待读取历史记录。 ([#622](https://github.com/ZigaoWang/zigzag/issues/622))
- 在浅色和深色空间之间轻扫切换，现在一气呵成：每个空间的标签页从头到尾都保持自己的颜色，松手前深色空间里的标题不会再消失，窗口的颜色也会随着手指从一个空间渐变到下一个。
- 轻扫到另一个空间时，它的页面会和标签页一起滑进来，不再在松手前一直显示空白页；页面绘制好后会直接换成真实页面，不会闪一下。列表从指针下面滑过时，标签页也不会再高亮或弹出预览。
- “透明度”拉到最大时，“透明”玻璃透出桌面的颜色，但会模糊处理，其他窗口的文字不会在侧边栏文字底下看得清；空间的颜色也只叠一次，不再叠两次。
- “透明”玻璃在使用电池时也保持透明，和 macOS 自己的半透明边栏一样。只有低电量模式下才会显示为“磨砂”，空间编辑器会在“玻璃”下面说明。

## [0.10.0] - 2026-11-29

“与 iCloud 同步”让你的空间、固定标签页、收藏和设置在每台 Mac 上保持一致，从屏幕边缘调出的边栏可以在旁边预览网页。Zigzag 还新增了十一种语言，“兼容模式”用一个开关就能关掉可能让网站出问题的功能，下载规则也可以转交下载好的文件。

### 新功能
- “设置 › 通用”新增“与 iCloud 同步”：你的空间、个人资料、固定标签页、文件夹、收藏、实时文件夹和设置会在登录同一 iCloud 的每台 Mac 上保持一致，存放在你自己 iCloud 的私有数据库里。打开的标签页、历史记录、网站数据和扩展留在各自的 Mac 上，密码仍通过 iCloud 钥匙串同步。打开它时，这台 Mac 的资料库会与 iCloud 里的合在一起：两边都有的内容以较新的修改为准，不经询问不会移除任何内容，并且会先存一份备份。“设置”会显示上次同步的时间，比如“上次同步：5 分钟前”。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 从屏幕边缘调出的边栏可以预览网页：把指针停在标签页上，它的网页就会出现在边栏旁边，盖在你正在用的 App 上面，在标签页之间移动时也会一直显示。只要指针还在面板上，它就会一直显示；面板消失或按下 Esc 时，它会收起。休眠的标签页只显示名称，仍保持休眠；点按它的行或卡片，就会在 Zigzag 里切到这个标签页。感谢 [Lakeland97](https://github.com/Lakeland97)。([#365](https://github.com/ZigaoWang/zigzag/issues/365), [#534](https://github.com/ZigaoWang/zigzag/pull/534))
- Zigzag 现在支持日语、韩语、德语、法语、意大利语、西班牙语、巴西葡萄牙语、俄语、荷兰语、波兰语和土耳其语，用词和 Apple 在各语言的 macOS 和 Safari 中一致。它会跟随 Mac 的语言，也可以在“设置 › 通用 › 语言”里选择。
- “兼容模式”是“网站设置”里“此网站”的第一行，给不能正常使用的网站用：一个开关就能在这个网站上关掉扩展、广告拦截、Cookie 弹窗和已隐藏的元素，关掉后你之前对它们的选择都会恢复。打开时“网站设置”会显示为强调色，“设置 › 隐私 › 网站权限”也会列出它。感谢 [Lakeland97](https://github.com/Lakeland97)。([#497](https://github.com/ZigaoWang/zigzag/issues/497))
- 下载规则可以转交文件而不是地址：把“转交”设为“文件”，Zigzag 会先用网页的登录状态下载，再把存储好的文件交给 App、脚本或服务。链接仍然转交地址；转交文件时，模板可以用 {file} 或 {file_url} 取得存储的文件。感谢 [Lakeland97](https://github.com/Lakeland97)。([#529](https://github.com/ZigaoWang/zigzag/issues/529))
- 下载规则可以用 {file_raw} 把存储好的文件本身发送给服务，所以“发送到 rTorrent”现在会交出 .torrent 文件，也能用于私有 Tracker。服务的用户名和密码保存在钥匙串里，而不是写在地址中。感谢 [Lakeland97](https://github.com/Lakeland97)。([#550](https://github.com/ZigaoWang/zigzag/pull/550))
- 实时文件夹的菜单最上面会显示上次更新的时间，比如“5分钟前更新”，获取时显示“正在更新…”，菜单开着时也会随之变化。文件夹检查新页面时，图标角上的标记会显示一个转动的圆环，就像“邮件”检查邮箱时那样。
- “新建实时文件夹”和“编辑实时文件夹”先问来源，菜单和输入框对齐，下方会说明文件夹会显示什么，以及每 30 分钟检查一次（低电量模式下每小时一次）。这里会显示文件夹自己的图标，和边栏里一样，点按图标就能更换。名称留空时会显示将使用的名称，GitHub 不可能有的用户名会被标出。
- “设置 › 外观 › 指向链接时显示链接地址”：关掉后，指向链接时页面角落不会再显示链接地址，浏览器窗口、Zigzag Mini、网页应用和标签页概览都一样。感谢 [sarekhamri](https://github.com/sarekhamri)。([#537](https://github.com/ZigaoWang/zigzag/issues/537))
- “设置 › 外观 › 较短的浮动边栏”：边栏隐藏时，浮现在页面上的边栏高度是窗口的三分之二，上下各留出六分之一，窗口按钮留在它旁边的栏里。停靠的边栏不变。感谢 [sarekhamri](https://github.com/sarekhamri)。([#538](https://github.com/ZigaoWang/zigzag/issues/538))
- “设置 › 外观 › 已固定标签页显示为方块”：不在文件夹里的已固定标签页会以方块显示在收藏下方，和收藏在同一个网格里，中间隔一条细线；打开、卸载、菜单和拖移都和它们的行一样。文件夹和里面的页面仍然是行。感谢 [sarekhamri](https://github.com/sarekhamri)。([#539](https://github.com/ZigaoWang/zigzag/issues/539))
- “设置”里的长列表现在像“网站权限”一样折叠成方框：“快捷键”的每个菜单、每条下载规则（保存的回答在里面）、每类功能标志，以及超过三项时的“开发者模式中的网站”“受信任的证书”和“网页尺寸”。“查找设置”仍会展开匹配项所在的方框。感谢 [Lakeland97](https://github.com/Lakeland97)。([#536](https://github.com/ZigaoWang/zigzag/issues/536))
- “网站权限”自带的搜索和“查找设置”现在也能按权限和选择找网站：输入“摄像头”“通知”或“阻止”，就能看到做了这个选择的每个网站，各自在网站名称下面。感谢 [Lakeland97](https://github.com/Lakeland97)。([#532](https://github.com/ZigaoWang/zigzag/issues/532))
- “历史记录”的搜索不区分重音和大小写，能按任意顺序找到每个词并标出来，也不会把匹配的结果藏在叠起来的一组里；一天的每个时段只有一个标题，同一网站的两个页面仍是两行，列表还能响应方向键、Delete、⌘Return、⌘F，以及能移除整个网站的右键操作。
- 在触控显示屏或用作随航的 iPad 上，手指打开的菜单行更高，点一下小按钮的紧邻处就会按到它，在选中的多个标签页之一上触摸并按住会把它们一起带走，手指也更容易抓住边栏的边缘。
- 新设置“设置 › 标签页 › Vim 键位”，默认关闭：⌃J 和 ⌃K 在边栏里上下移动，⌃H 和 ⌃L 前往上一个和下一个空间，⌥⌘ 加方向键照常可用。命令栏打开时，⌃J 和 ⌃K 在它的列表里移动。感谢 [Laughing0900](https://github.com/Laughing0900)。([#567](https://github.com/ZigaoWang/zigzag/issues/567))

### 更改
- 双指向后、向前轻扫更顺滑了，滑动距离更短或轻轻一拨就能触发，页面不会上下漂移，也不会错位，在标签页、分屏浏览和 Zigzag Mini 中都一样。
- “关于 Zigzag”里的“你的 Zigzag 卡片”重新画成了一张真正的卡片：名字更大，“自”后面带月份和年份，Z 压印在角上，质感可选磨砂玻璃、珠光箔、阳极氧化石墨和亚麻纸，每种的名称写在色样旁边。“存储为图片”和“共享”会生成 2400 × 1500 的图片，卡片放在相配的背景上。
- “帮助 › 报告问题”现在会记下服务器 10 秒内没有响应、或 30 秒后仍什么都不显示的网页，包括网站和每一步用了多长时间，以便分清失效的网站和缓慢的网站。无痕浏览窗口不会记下任何内容。([#548](https://github.com/ZigaoWang/zigzag/issues/548))
- 轻扫返回和前进的样子现在和 Mac 的其他地方一致：网页随手指滑到一边，露出上一页的画面，画面越露越亮，网页边缘带着柔和的阴影；前进时，下一页从右边滑到当前网页上面。触发距离还是原来那么短，松手后网页会立刻一下滑完剩下的路，加载时上一页会铺满窗口，栏里也会显示它的名称，再慢的网页也不会让轻扫卡在半路。一到松手就能返回的位置，上一页会随着触控板的轻震变亮、落到位，并显示它的名称。打开 Zigzag 后还没看过的网页会显示它的颜色、图标和标题。打开“减弱动态效果”时，网页会在原地淡入淡出。
- “全屏视频铺满”选“整个屏幕”时，指针移到顶部不再让顶栏滑下来盖住视频，和 Safari、Chrome 一样。按 Esc 照旧退出，⌘L 和 ⌘T 会在输入时让顶栏滑下来，⌘F 照旧在页面中查找。([#462](https://github.com/ZigaoWang/zigzag/issues/462))

### 修复
- 网页上打开 Zigzag Mini 时，在变暗的网页上滚动不会再把后面的网页滚走。感谢 [Lakeland97](https://github.com/Lakeland97)。([#531](https://github.com/ZigaoWang/zigzag/pull/531))
- 允许网站访问这台 Mac 上的 App 之前的说明，现在按顺序写清楚了：先开启这个设置，再在“网站设置”里开启每个网站，关闭这个设置会停止所有网站。感谢 [Lakeland97](https://github.com/Lakeland97)。([#533](https://github.com/ZigaoWang/zigzag/issues/533))
- 在“设置”中，标题旁边有按钮或搜索框的列表，比如“网站存储的数据”或“转交下载和链接”，不会再紧贴在这些控件下面，和其他标题下面留出一样的间距。感谢 [Lakeland97](https://github.com/Lakeland97)。([#527](https://github.com/ZigaoWang/zigzag/issues/527))
- “设置”打开得更快了。每个部分在第一次打开时才生成，折叠的方框在展开或被搜索时才生成，所以在“通用”打开“设置”时不会再生成“下载”“快捷键”或“开发者”。感谢 [Lakeland97](https://github.com/Lakeland97)。([#536](https://github.com/ZigaoWang/zigzag/issues/536))
- “设置”在“个人资料”打开时，如果有许多已不在列表中的个人资料数据，不会再卡住：超过三个后，它们会折叠成一个写明数量的方框。
- 翻译过的网页在变化时仍保持翻译：滚动时载入的帖子和评论、网页更新的文字，以及像 Reddit 这样不重新载入的网站的另一个页面，都会随到随译，长网页也会一直翻译到底，而不是中途停下。
- ⇧⌘T 可以找回用 ⌘W 关闭的固定标签页：它会在原来的行里重新载入，回到当时的网页和历史记录。感谢 [Lakeland97](https://github.com/Lakeland97)。([#549](https://github.com/ZigaoWang/zigzag/issues/549))
- 解锁 Mac 后，Zigzag 的窗口会立即按原样显示。全屏时屏幕不会再先黑一下，在窗口中时后面的窗口也不会再短暂透出来。
- 和其他 Mac App 一样，按住即可打开菜单，滑到某一项上松开就能选择它：在标签页、收藏、文件夹、空间或边栏上按住右键或按住双指点按，或者按住菜单按钮，比如边栏的 +、… 按钮或下拉菜单，菜单现在会在按下时就打开。在标题栏里右键点按边栏的“后退”或“前进”，又会打开它的列表了。
- 在固定的页面或收藏上按 ⌘T 再按 ⌘W，会像在普通标签页上那样回到它，而不是回到列表里的某个标签页。
- 网页不会再在 window 上找到 `browser` 这个名称，与 Chrome 和 Safari 一致，所以检查它的网站不会再把 Zigzag 当成扩展的页面。感谢 [Lakeland97](https://github.com/Lakeland97)。([#551](https://github.com/ZigaoWang/zigzag/issues/551))
- 关闭一个固定的页面后又取消了它的固定，这时按 ⇧⌘T，它会回到新标签页打开的位置，而不是标签页的最上方。
- 显示过 AI 应用窗口后，从屏幕边缘调出的边栏不会再带着那个窗口的标签页出来；它始终是你自己某个窗口的边栏。
- 边栏上“下载”按钮的下载进度环，在任何空间颜色上都很容易看清：圆环更粗，下面有一圈看得见的底轨，颜色也和边栏明显区分开。([#564](https://github.com/ZigaoWang/zigzag/issues/564))
- 在屏幕边缘的边栏旁边或在 Zigzag Mini 里查看的网页，不会再进入休眠、留下一个空白页；如果仍然休眠，会显示它的名称卡片。
- 点进从屏幕边缘调出的边栏后，它会响应菜单栏的按键：⌘W 关闭高亮的标签页，⌘R 原地重新载入它，⌘L 则会像 ⌘T 一样把窗口调到前面来编辑地址。在旁边网页里按下的键属于那个网页，所以 ⌘W 会把网页收起。边栏的“下载”按钮会在面板里打开下载列表，+ 里的“新建文件夹”“新建实时文件夹”和“新建空间”也都在面板里完成，不会把窗口调到前面。指针移向某一行的途中，旁边的网页不会再收回去；“设置”“历史记录”和“归档”现在也像其他网页一样显示在那里。感谢 [Lakeland97](https://github.com/Lakeland97)。([#558](https://github.com/ZigaoWang/zigzag/issues/558))
- 屏幕边缘的边栏旁展开着网页时切换空间，这个网页会立即交还给它的标签页，边栏在新空间上也保持展开。切换后马上停住指针，不会再把你刚离开的空间里的网页调出来。([#556](https://github.com/ZigaoWang/zigzag/issues/556))
- 通过隐藏框架交出文件的网页应用，比如飞书文档的“下载为 Word、PDF 或 Markdown”，导出时又能存储文件了，不会再没有反应。再点一次后的第二次导出也能完成，Zigzag 拦下的下载总会提示。打开“下载文件前先询问网站”时，它会先询问，和网页自己的下载一样。([#535](https://github.com/ZigaoWang/zigzag/issues/535))
- 通过“与 iCloud 同步”在另一台 Mac 上更改的设置，现在会立即生效，不用等到重新启动：兼容模式会在该网站上关闭扩展，并显示在“网站设置”里；广告拦截、深色网页、边栏和地址栏的位置、网页缩放、快捷键、窗口间共享的标签页、网站图标和开发者工具也都会跟着更新。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- Zigzag 打开较旧的资料库副本时（比如从时间机器恢复的副本），“与 iCloud 同步”现在会先把这份副本存为备份，再从 iCloud 将它更新；提示也会直接说明这一点，并提供“在‘访达’中显示”，不再听起来像是你的资料库被覆盖了。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 打开“与 iCloud 同步”且有数千个固定标签页时，Zigzag 在存储同步内容的过程中不会再每隔几秒卡顿一下。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- iCloud 里的资料库副本被重置后，即使是发送更改时先发现了重置，“与 iCloud 同步”现在也会把这台 Mac 的资料库重新与它合在一起，而不会关闭同步并说资料库已在另一台 Mac 上被移除。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 使用“与 iCloud 同步”时，时钟调快了的 Mac 不会再在两台 Mac 同时编辑时每次都胜出：以 iCloud 的时钟为准，较晚的编辑胜出。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 使用“与 iCloud 同步”时，如果设置合起来对 iCloud 来说太大，比如数千个网站的样式、深色网页和图标，现在会在“上次同步”下方说明，而不会在什么都没上传时仍显示“上次同步”。固定标签页和空间会继续同步，其他 Mac 的设置也照常传来。某个固定标签页对 iCloud 来说太大时，“设置 › 通用”也会提示。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 重新打开“与 iCloud 同步”后，在 Zigzag 仍在读取 iCloud 时固定的网页，不会再从边栏消失几分钟。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 设置自动代理配置脚本的扩展（比如 Hotspot Shield 连接时就会这样做），现在会被告知 Zigzag 拒绝了它，而不会以为代理已经设好，你的网页却没有经过它。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 快速向后或向前轻扫时，触控板又会有触觉反馈：在松开就会后退或前进的那一刻震动一次，快速一拨也一样。如果手指在滑满距离前停下，这时松开会弹回原处，与 Safari 一致。用手指在触摸屏上轻扫没有触觉反馈，网页可能还要自己处理这次轻扫时也没有。
- 边栏隐藏并滑出盖在网页上时，从它打开菜单不会再让边栏收回、只留下菜单浮在网页上。边栏会一直保持滑出，直到菜单关闭；如果指针不在边栏上，它才会滑回去。
- 在标签页概览的搜索里输入时，或者在繁忙的 Mac 上回到正在显示“设置”的窗口时，Zigzag 不会再卡住一秒或更久。
- 向后、向前轻扫更紧跟手指，即使在繁忙的网页上也更顺滑；打开很多标签页时，Zigzag 也不会再每分钟停顿一下。
- 在网页中输入后按 ⌘Z，不会再偶尔让 Zigzag 退出。
- 空间的固定标签页折叠时，只显示已载入的网页。用 ⌘W 或它的 × 关闭的固定标签页会保留它的行，直到指针离开边栏，这样指针下面不会有东西移动；休眠的或自 Zigzag 重新打开后没有载入过的固定标签页不再显示。合上的文件夹下的网页也一样。([#576](https://github.com/ZigaoWang/zigzag/issues/576))
- 网页未载入的固定标签页、固定方块和收藏不再变暗，图标外面会有和未载入标签页一样的虚线圈；边栏、浮动边栏和从屏幕边缘调出的边栏里都是这样。([#577](https://github.com/ZigaoWang/zigzag/issues/577))
- 空间名称旁边的个人资料名称只在你的空间分属多个个人资料时显示，所以删除一个有自己个人资料的空间后它就会消失；点按它会打开“设置 › 个人资料”。折叠固定标签页的箭头与空间名称在同一高度。([#578](https://github.com/ZigaoWang/zigzag/issues/578))
- 边栏里的地址与下面各行从同一个左边缘开始。([#587](https://github.com/ZigaoWang/zigzag/issues/587))
- 左右滑动前进后退不会再卡住了。刚开始滑时页面跟手指一点不差。在松开就会前进或后退的那一刻松开手指、Mac 却漏掉了这个动作，下次碰触控板时照样会前进或后退，不会一直停在屏幕上；后退之后马上滚动，也不会再闪一下旧页面。([#579](https://github.com/ZigaoWang/zigzag/issues/579))
- 小播放器现在只在你真正在看的视频上出现，和 Chrome、Arc 一样：有声音地播放、有真正播放器那么大、在画面里，而且是你自己点开的或已经播放了一会儿的。x.com 这类信息流里静音自动播放的视频、淘宝这类购物网站上的小商品视频和链接预览，在你切换标签页或离开 Zigzag 时不会再弹出小播放器。([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 在触控屏上，轻点小播放器会显示它的控制按钮，再点一下会隐藏。([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 在讲解视频页这类有好几个同样大小播放器的页面上，小播放器会显示正确的视频，而不是一张黑卡片；它显示不了的视频会显示网站名称，控制按钮照常可用。控制按钮的淡入更柔和，底下的暗色也更浅。([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 从屏幕边缘调出的边栏旁边的网页，只要指针还在面板上就会一直显示，移向“下载”、+ 或空间名称的路上也不会收起。切换空间时它的位置也会保留，显示新空间的空白页，直到你把指针停在新空间的某个标签页上。感谢 [Lakeland97](https://github.com/Lakeland97)。([#556](https://github.com/ZigaoWang/zigzag/issues/556), [#572](https://github.com/ZigaoWang/zigzag/pull/572))
- Mac 上的文本文件，比如 README.md、.txt 或日志，中文、日文、箭头等字符会正常显示，不再像“ç®€ä½“”这样乱码。和 Chrome 一样，UTF-8 文件会按 UTF-8 读取。
- 在触控显示屏上，手放下时第一根手指即使稍微上下动了一点，两根手指横扫网页也能返回或前进，不会再让网页上下滚动。第二根手指晚一点落下、全屏，以及 YouTube 这类网页上都每次有效；这类网页只在能往那个方向滚动的地方才接管横扫。起手是上下滑的，照常滚动。“帮助 › 报告问题”现在还会列出你在网页上最近五次触控手势是怎么识别的，不含任何网址。([#581](https://github.com/ZigaoWang/zigzag/issues/581))
- Mac 设为始终显示滚动条时（比如接了鼠标），深色网页上显示的是和 Safari 一样的 Mac 自带细深色滚动条，右边不再有一条宽宽的浅灰色带子。
- 入门指南圈出要点击的地方时，圆环会贴合它的圆角，在边栏边缘也是如此。
- 用 ⌘Z 或 ⇧⌘T 找回的标签页再按 ⌘W 关闭，会像新标签页那样回到你原来所在的标签页，而不是跳到别的标签页。([#601](https://github.com/ZigaoWang/zigzag/issues/601))
- 全屏时，在占满屏幕的视频上方落下的栏现在是不透明的，网页自己的标题不会再透出来或撞上栏里的按钮，视频的“进入全屏幕”按钮也会移到栏下方。全屏网页上方不会再留着边栏按钮：在触控显示屏上，轻点顶部角落会让它出现一会儿，和在窗口里一样；在窗口里，它的底衬现在会顺着窗口的圆角。
- 向后或向前轻扫时，页面滑开后露出的又是要去的页面的画面，而不是你刚才所在的页面。([#611](https://github.com/ZigaoWang/zigzag/issues/611))

## [0.9.6] - 2026-11-27

0.9.5 的修复：WebKit 的网络进程结束后登录状态还在，Bitwarden 的“使用生物识别解锁”，会设置闹钟的扩展，全屏视频被网站自己的栏盖住，⌘T 之后马上 ⌘W，拼音切换到英文，以及让 Mac 图形处理器一直忙碌的透明窗口。

### 修复
- 拼音输入到一半切换到英文时，字母之间不再留下空格，网页和地址栏里都是，与 Chrome 一致。
- 玻璃选为“透明”的空间，在 Zigzag 什么都没做时（即使是空白页或“设置”）不会再让 Mac 的图形处理器一直忙碌。之前 macOS 每一帧都要重画整个窗口和它的阴影，现在只在有变化时才重画。更新卡片的进度条在隐藏时也不会再继续滑动。
- 地址栏放在页面上方、空间设为透明时，播放视频不再让 Mac 的图形处理器比关掉地址栏时忙得多。窗口的玻璃现在只留在边栏后面，而不是整个窗口。
- 窗口静止不动时，不会再让 Mac 的图形处理器一阵阵忙碌：之前有不改变当前空间的变化（比如网站的新图标）或电池报告电量时，整个窗口都会从它的颜色渐变到同样的颜色。
- 关闭刚用 ⌘T 打开的标签页，会像 Safari 和 Chrome 一样回到你之前所在的标签页，而不是下面的那个。
- 空间的固定标签页折叠时，或者在合上的文件夹下显示时，用 ⌘W 关闭固定标签页不会再让它的行从边栏里消失：它会以未载入的状态留在那里，直到你切换空间，或者再次展开或折叠固定标签页或那个文件夹。
- 请求显示通知的网站（比如 Zoom 的网页版）在请求时不会再因为脚本出错而无法使用。感谢 [Lakeland97](https://github.com/Lakeland97)。([#551](https://github.com/ZigaoWang/zigzag/issues/551))
- 在 Mac 内存不足时休眠了几个小时的标签页，醒来后不再被登出 Azure DevOps、Microsoft 365 等网站：如果 WebKit 中保存登录 Cookie 的部分停止了（内存紧张时 macOS 可能会让它停止），Zigzag 会在页面加载前把它们放回去。退出后再打开 Zigzag 继续上次的会话，这些登录状态也会保留。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- Bitwarden 的“使用生物识别解锁”现在能连上 Bitwarden App 了。之前 Zigzag 告诉 Bitwarden 它已经能和 App 通信，所以 Bitwarden 从不申请，Zigzag 却又不让它连 App。现在 Bitwarden 会申请，Zigzag 会问你是否允许。如果之前打开过生物识别，请在 Bitwarden 的设置里把“使用生物识别解锁”关掉再打开。感谢 [retorquere](https://github.com/retorquere)。([#484](https://github.com/ZigaoWang/zigzag/issues/484))
- 批准一个要求更多权限的扩展更新后，不会再事后收回你已允许的内容，比如 Bitwarden 为“生物识别解锁”与其 App 的连接。感谢 [retorquere](https://github.com/retorquere)。([#484](https://github.com/ZigaoWang/zigzag/issues/484))
- 在扩展还在启动时移除个人资料，不会再导致 Zigzag 退出。
- 即使有休眠的标签页，iCloud 密码也能在登录页上设置好：请求休眠标签页的框架不再失败，和 Chrome 一样。
- The Marvellous Suspender 等会设置闹钟的扩展又能用了：设置闹钟现在会返回 Promise，和 Chrome 一样。
- 全屏播放的视频不再被网站自己的顶栏或侧栏盖住，比如 Bilibili。([#543](https://github.com/ZigaoWang/zigzag/issues/543))
- 在不显示窗口按钮的地方，后退、前进和重新载入按钮前不再留出放窗口按钮的空位，比如菜单栏落下之前的全屏。感谢 [Lakeland97](https://github.com/Lakeland97)。([#542](https://github.com/ZigaoWang/zigzag/issues/542))
- “每行收藏数”设为“自动”时，收藏会均匀分布在各行：一行能放四个时，六个收藏会排成两行各三个，而不是四个加两个。
- 选中的收藏在列数变化时，顶部的边会跟着方块的宽度变化。

## [0.9.5] - 2026-11-25

可以导出你的数据，随时带走一切；实时文件夹；拖动就能嵌套标签页；繁体中文界面；视频全屏留在浏览器里；地址栏可以自动隐藏；从屏幕边缘拉出边栏；Zigzag 在每个网页里做的事更少，滚动更流畅；网页按屏幕完整的 120 Hz 绘制；触控屏用起来更顺手；导入 Dia 时带上固定标签页；按住后退或前进可以选历史网页；重启后登录和 YouTube 影院模式都还在；设置里可以选密码管理器扩展。

### 新功能
- 从 Dia 导入时，侧边栏也会一起过来，和从 Arc 导入一样。每个 Dia 个人资料的已固定标签页会固定到它的书签所在的空间里，分屏还是并排，Dia 的收藏会变成收藏；打开“打开的标签页”的话，那里开着的标签页也会过来，点到时才加载。再导入一次只会加上新的内容。([#511](https://github.com/ZigaoWang/zigzag/issues/511))
- 按住后退或前进按钮，会列出那个方向的网页，可以直接选一个跳过去，和 Safari、Chrome 一样。按住滑到某个网页上松开就会打开它，也可以先松开再点。侧边栏、网页上方的栏、分屏、Zigzag Mini 和网页 App 里都能用；在触控屏上用手指按住也会打开同样的列表。右键点按仍然可以打开它，现在用的是 Zigzag 自己的菜单。([#509](https://github.com/ZigaoWang/zigzag/issues/509))
- “设置 › 标签页 › 全屏视频铺满”选“整个屏幕”时，视频全屏现在留在浏览器窗口里。窗口进入自己的全屏空间，和“显示 › 进入全屏幕”一样，侧边栏和顶栏让开；把指针移到顶部，顶栏就会滑下来。分屏时视频只铺满自己那一格。按 Esc 窗口恢复原样，原本就在全屏的窗口保持全屏。视频右上角的按钮照旧可以让视频单独全屏。网页 App、Zigzag Mini 和迷你播放器的全屏和以前一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#462](https://github.com/ZigaoWang/zigzag/issues/462))
- Zigzag 新增繁体中文界面。在“设置 › 通用 › 语言”中选取，重新启动 Zigzag 即可切换。感谢 [aliceric27](https://github.com/aliceric27)。([#505](https://github.com/ZigaoWang/zigzag/issues/505))
- 打开“设置 › 外观”里的“从屏幕边缘拉出边栏”后，边栏可以在你正在用的 App 上面拉出来，就像隐藏的程序坞那样。把指针推到边栏那一侧的屏幕边缘停一下，空间、收藏、标签页和正在播放的内容就会出现在那个 App 上面。点按标签页、收藏或新标签页，Zigzag 会像从程序坞点开一样来到前面并打开它；把指针移开，边栏就收回去，原来的 App 仍在前面。屏幕角落、程序坞或台前调度所在的那一侧，以及通往另一块显示器的边缘都不会拉出边栏。默认关闭。感谢 [Lakeland97](https://github.com/Lakeland97)。([#363](https://github.com/ZigaoWang/zigzag/issues/363))
- AI 应用可以在后台工作，屏幕上什么都不显示：打开“设置 › 自动化 › 让 AI 应用在后台运行”（默认关闭，且需要同时打开“允许 AI App 使用 Zigzag”）。它们会在自己的“AI 应用”个人资料中获得一个隐藏窗口，看不到你的窗口和标签页；这个空间不会出现在你的边栏和空间列表里，你可以在“设置 › 个人资料”中删除这个个人资料。两个开关都打开时，用 `--headless` 打开 Zigzag 会只为它们运行，在你自己打开之前不显示 Dock 图标和窗口，用完后会自行退出。这个个人资料拿不到你的任何东西：没有存储的密码（网站登录用的也没有）、证书或通行密钥，没有你给网站的权限，不会用你的下载规则，你设为在某个空间中打开的网站也不会从这里被送走，也连不到这台 Mac 上的 App，它的标签页不会进入你的归档。它们的网页一开始就是静音的，不能全屏盖住你的屏幕，也不能写入你的剪贴板；下载的文件放在它们自己的文件夹里，不会出现在你的下载列表和程序坞中。后台没有人能回应网页，所以网页的对话框会被直接关闭，并告知应用。菜单栏中会有一个项目表明它们正在工作，并提供“显示 AI 应用窗口”（观看它们工作）和“停止 AI 应用”。AI 应用正在使用的标签页也不会再在它使用时被休眠、归档或清除。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- 存储网页的扩展（`chrome.pageCapture`）现在能用了：可以像在 Chrome 里一样，把标签页存储为一个 MHTML 文件，连同它的样式、图片和框架，Chrome 等浏览器能把它当作网页打开。只适用于扩展可访问的网站上的网页。网页载入的内容中，只有图片、样式表和字体会存进去，和 Chrome 一样；来自扩展不能访问的网站的框架不会存进文件。感谢 [OnurrUgur](https://github.com/OnurrUgur)。([#488](https://github.com/ZigaoWang/zigzag/issues/488))
- “文件 › 导出你的数据…”可以把你的空间、已固定标签页和收藏存成书签文件，Chrome、Safari、Firefox 等浏览器都能导入，每个空间是一个文件夹，里面的文件夹和网页按边栏的顺序排列。也可以存一份 Zigzag 备份，包括空间、文件夹、分屏浏览、收藏、个人资料、网站设置和设置，愿意的话还有打开的标签页和历史记录；在这台或另一台 Mac 上连按备份文件，或在导入窗口里选取它，Zigzag 会先问你再恢复，已有的内容不会重复。密码仍在“密码”窗口里单独导出。“设置 › 通用”和命令栏里也能找到它。([#518](https://github.com/ZigaoWang/zigzag/issues/518))
- 页面上方的地址栏可以自动隐藏了。“设置 › 外观 › 地址栏放在页面上方”现在有“关闭”“自动隐藏”和“始终”三个选项，原来开着的会保持“始终”。选“自动隐藏”时，向下滚动地址栏会跟着页面往上收，页面占用它的位置；重新向上滑动、滚到页面最顶部、把指针移到窗口顶部、按 ⌘L，或者在触控屏上轻点它原来的位置，它就会回来。在页面里输入或者页面自己滚动时，它保持不动，窗口按钮也跟着它一起收起和出现。分屏时每个页面的地址栏跟着自己的滚动。感谢 [Lakeland97](https://github.com/Lakeland97)。([#359](https://github.com/ZigaoWang/zigzag/issues/359))
- 实时文件夹，和 Arc 一样。在边栏的 +、空间菜单或文件夹菜单里选“新建实时文件夹…”，粘贴订阅源的地址，或者直接粘贴网站地址，也可以选一个 GitHub 列表（你打开的拉取请求、指派给你的议题或请你审查的拉取请求）并输入用户名。文件夹会自己填上最新的页面，每半小时在后台检查一次，新页面带一个圆点，打开后就消失。它的菜单里有“全部标记为已读”、“立即更新”和“编辑…”，订阅源取不到时也会说明原因。把页面拖出来，就会固定在你放下的地方。GitHub 列表只显示公开仓库，因为 Zigzag 不会为此登录 GitHub。
- 设置里的长列表可以折叠了。“隐私 › 网站权限”里每个网站是一个方框，写着网站名、有几项设置和“忘记”，设置都在里面；“扩展”里每个扩展是一个方框，带着它的开关，网站访问和隐私窗口的设置在里面；“网站存储的数据”里每个网站是一个方框，打开后是它的 Cookie 和缓存，可以单独清除，清除前会先问你，垃圾桶照样删除这个网站的全部数据。超过三个时方框默认折叠；点按它，或按空格键或 →，就会打开，设置开着的期间会保持你留下的样子。网站或扩展达到八个时，标题旁会有搜索栏来筛选列表，“查找设置”也会打开匹配项所在的方框。感谢 [Lakeland97](https://github.com/Lakeland97) 的建议。([#368](https://github.com/ZigaoWang/zigzag/issues/368))
- 把标签页往右拖，就能嵌套到上方的标签页下面，上方的标签页下面还没有标签页也可以；往左拖就会移出来。拖动时的线会显示它会落在哪一层。用键盘的话，“显示 › 嵌套标签页”（⌃⇧→）把当前标签页放到上方的标签页下面，“取消嵌套标签页”（⌃⇧←）把它移出来。感谢 [bkonia](https://github.com/bkonia) 的建议。([#523](https://github.com/ZigaoWang/zigzag/issues/523))
- 实时文件夹可以跟踪某个 GitHub 用户自有仓库里所有未关闭的议题或拉取请求，不管是谁发起的，维护者的文件夹会随新内容自动填满。其他 GitHub 列表的名字也写清楚了：发起的拉取请求、分配的议题、审查请求。
- 实时文件夹在边栏里会显示它对应网站的图标，GitHub 列表就显示 GitHub 的图标，角上有一个小的实时标记，一眼就能认出来。
- 按住鼠标上的后退或前进键，会在指针旁列出那个方向的网页，和屏幕上的箭头按钮一样。滑到某个网页上松开就会打开它，也可以先松开再点。快速按一下还是只走一步。感谢 [Lakeland97](https://github.com/Lakeland97) 的建议。([#515](https://github.com/ZigaoWang/zigzag/issues/515))
- 打开“设置 › Zigzag Mini › 按住 Shift 点击的链接在页面中打开”后，按住 Shift 点击的链接会在 Zigzag Mini 里打开，就叠在你点击的页面上面，后面的页面变暗，而不是开一个单独的窗口。按 Esc、点击变暗的页面、按 ⌘W 或切换标签页就会收起；点“在独立窗口中打开”，同一个页面会进到它自己的 Mini 窗口，不用重新载入。默认关闭，按住 Shift 点击和以前一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#481](https://github.com/ZigaoWang/zigzag/issues/481), [#501](https://github.com/ZigaoWang/zigzag/issues/501))

### 修复
- 英文页面不会再因为页面上的一排语言名称，就提示从印地语或马拉地语翻译；几行地名之类的短文字也不会再让页面被认成别的语言。“系统设置 › 语言与地区”列表里的任何一种语言的页面都不再提示翻译，除非你把这种语言设成了总是翻译。 ([#510](https://github.com/ZigaoWang/zigzag/issues/510))
- 在触控屏上，两指在页面上左右滑动又能前进后退了，箭头、距离和快速轻扫都和触控板一样；之前页面只会跟着滚动。上下滑动照样滚动页面，双指捏合照样缩放，地图、轮播图这类自己处理左右滑动的页面，滑动还是交给页面。
- Zigzag 重新打开上次的会话时，YouTube 的影院模式和靠会话 Cookie 保持的登录在重启后都还在，和 Chrome 一样。“启动时”设成“打开一个新窗口”的话，它们照旧不保留；无痕浏览窗口什么都不留。
- 在触控屏上，一个接一个地点标签页，每个都能选中了。之前刚点完一个标签页，马上点旁边那个，会变成给它改名，像在同一个标签页上点两下那样。
- 在触控屏上，点标签页、收藏或侧边栏里的按钮，都和鼠标点一样有效，即使 macOS 没有为这次点按发出点击；连续快速点按也每次都算。
- 在触控屏上，拖动标签页、固定标签页、文件夹、收藏和空间圆点，手感和 iPad 一样了。按住大约三分之一秒，它会马上在手指下浮起来；挪动几个点就开始拖，跟着手指走。只有手指再停一会儿不动，才会打开菜单，所以菜单不会再挡住拖动。浮起之后列表不会在拖动时滚走；把标签页拖到列表顶部或底部附近，列表会跟着滚动，越靠边越快。
- “设置 › 密码 › 密码管理器”里，Zigzag 和“iCloud 密码”后面会列出你打开的每个密码管理器扩展，比如 Bitwarden 或 1Password。由它管理密码时，勾选的是它，而不是 Zigzag。选它会关掉 Zigzag 自己的“提示存储密码”和“填写存储的密码”，再选 Zigzag 就会重新打开。
- 在触控屏上，两指滑动大约 2 厘米就能前进后退，和触控板上的手感一样，不用再滑两倍远；页面宽度刚好放得下时，手指左右拖动也不会再让整页往旁边滑。
- 网页现在按屏幕的完整刷新率绘制，在 ProMotion 屏幕上每秒最多 120 次，和 Chrome 一样，滚动和动画更流畅。滚动时跟不上的重型网页（比如登录后的 GitHub）会稳定在 60，直到你去别的网站，不再一顿一顿的。在“设置 › 开发者 › 功能标志”里打开 Prefer Page Rendering Updates near 60fps，仍然可以让所有网页都保持 60。([#394](https://github.com/ZigaoWang/zigzag/issues/394))
- 标签页从睡眠中醒来后，会保留网页的会话存储（sessionStorage），有些网站把登录状态存在这里。以前标签页一进入睡眠就会丢掉它，这类网站每次回到标签页时都可能要你重新登录、再做一次双重验证。它只在标签页睡眠期间留在内存里，而且只交还给醒来后最先载入的那个网页。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 在触控屏上，两指在页面上左右滑动时，哪怕一根手指比另一根早一点落下，或者起手有点斜，也能前进后退了；之前大多会变成滚动页面。
- “显示所有标签页”(⇧⌘\) 打开和关闭都更流畅了。页面会更早开始缩进它的卡片，卡片落位时也不再卡一下：打开时要做的事少了，概览在两次打开之间一直准备好，离开的页面也会提前为它准备好。
- 在触控板上两指滑动时，手指一开始横向移动，箭头就会出现、网页也跟着动，不再慢半拍，一下就能看出会后退还是前进。指针下能横向滚动的内容，比如轮播图或地图，照样留着这个滑动；上下滚动不会出现箭头。([#508](https://github.com/ZigaoWang/zigzag/issues/508))
- 登录栏下面的已存储登录菜单，在你缩放网页、调整窗口或分屏大小，或者网页自己挪动登录栏时，会一直跟在登录栏下面；双指放大过的网页上也会出现在正确的位置。以前它停在刚打开的地方，盖住登录栏，本想点登录栏却可能填进一个登录信息。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 从 Dia 导入时，每个 Dia 个人资料都会变成一个空间，名字和 Dia 里一样，没有书签或固定标签页的也会建；Dia 没标明侧边栏标签页属于哪个个人资料时，会放进你在 Dia 里最后用的那个。([#511](https://github.com/ZigaoWang/zigzag/issues/511))
- 滚动 X、GitHub 和 linux.do 这类一直在变的长网页更流畅了，因为 Zigzag 在这期间自己做的事更少了：Cookie 弹窗的检查会等你停下滚动再进行；论坛随着你滚过的每个帖子改地址时，侧边栏的地址不再每次都重画；网页语言的判断也不再占用绘制窗口的时间。“帮助 › 报告问题”还会列出 Zigzag 卡住超过 50 毫秒的时刻，以及当时在做什么。滚动时网页里 Zigzag 自己的工作也更少了：只在可能开始滑动后退或前进时才监听滑动，只在网页加载后或你操作之后才找新的登录栏。
- 对 120 Hz 来说太重的网站，重新打开 Zigzag 后第一个网页就以 60 开始，不会再卡到 Zigzag 重新发现为止；网站会记住一个月，清除历史记录或网站数据时一并忘记。被限制到 60 附近的网页会等你停下滚动再换帧率，不会在滚动中途切换。开了低电量模式或 Mac 发热时，网页从 60 附近开始。([#519](https://github.com/ZigaoWang/zigzag/issues/519))
- “设置 › 开发者”里你改过的功能开关旁边有“还原”按钮，取代原来只显示的“已更改”；Zigzag 默认值和 WebKit 不同的开关（比如 Prefer Page Rendering Updates near 60fps）会在名字下面写明。
- 滑动后退或前进松手时，网页不会再先弹回原位才离开，而是顺着滑动方向再走一点、稍微变暗，然后下一个网页直接出现在原处，不用看箭头也知道滑动生效了。没滑够的话网页照样弹回去；开了“减弱动态效果”时网页不动。([#508](https://github.com/ZigaoWang/zigzag/issues/508))
- 在“设置 › 密码 › 密码管理器”里选中的密码管理器扩展，就算 Zigzag 不认识它的名字（比如 Litewarden），现在也算数：Zigzag 不再提示保存和填充密码，登录栏里不显示钥匙图标，通行密钥也交给它。像 Bitwarden、1Password 在 Chrome 里那样关掉浏览器自带密码保存的扩展，也会列在那里并同样算数，直到它把设置改回去，或者你停用、移除它。([#513](https://github.com/ZigaoWang/zigzag/issues/513))
- 你允许使用位置的网站现在能拿到你的位置。以前 macOS 从不询问 Zigzag 能否使用你的位置，“系统设置 › 隐私与安全性 › 定位服务”里也没有 Zigzag，所以你允许的网站（比如 Google 地图）始终找不到你在哪里。现在你第一次允许网站时，macOS 会询问一次。如果整台 Mac 的定位服务已关闭，或你拒绝了 Zigzag，网站会马上收到拒绝，而不是一直等下去。
- 按住 ⇧ 点按由网站自己打开的链接（比如 YouTube 和部分 Google 页面）时，也会和其他按住 ⇧ 点按的链接一样在 Zigzag Mini 里打开，不再变成弹出的标签页。感谢 [Lakeland97](https://github.com/Lakeland97)。([#522](https://github.com/ZigaoWang/zigzag/pull/522))
- 像 Property Mate 这样在后台打开一个最小化窗口来载入网页的扩展，不会再把窗口弹到最前面。和 Chrome 一样，窗口直接进入程序坞；不要求聚焦的窗口会在你的窗口后面打开，你的窗口仍在前面。感谢 [Lakeland97](https://github.com/Lakeland97)。([#521](https://github.com/ZigaoWang/zigzag/issues/521))
- 把登录状态存在标签页会话存储（sessionStorage）里的网站，比如 Microsoft 365，在 Zigzag 退出后重新打开上次的会话，或者为更新而重启后，你仍然是登录状态。睡眠中的标签页，或者退出时开着的标签页，会在网页载入前拿回它的会话存储，和 Chrome 一样。它保存在你的个人资料文件夹里，只有你能读取，私密窗口从不保存；清除这个网站的数据或关闭标签页时，它也会一起删除。“启动时”设为“打开新窗口”时会直接丢弃。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 网站或扩展为了让普通点按打开自己的查看器而特意去掉的链接，比如 Old Twitter Layout 里的引用推文，⌘-点按或中键点按照样在标签页里打开，现在由 Zigzag 里统一的一条规则处理，任何网站或扩展都能用：把地址放在 `data-zigzag-href` 里就行（[docs/extensions.md](https://github.com/ZigaoWang/zigzag/blob/main/docs/extensions.md)）。普通点按照样打开查看器。感谢 [Lakeland97](https://github.com/Lakeland97) 的设计方案。([#517](https://github.com/ZigaoWang/zigzag/issues/517))
- 把下载交给 App、脚本或服务的规则，现在可以按文件本身的类型（例如 torrent 或 pdf）来匹配，而不只看地址。下载站的下载地址往往看不出文件名，所以 .torrent 文件现在无论地址长什么样都能交给下载器。([#524](https://github.com/ZigaoWang/zigzag/issues/524))
- 因为 Zigzag Mini 链接、已安装的网站或后台的 AI App 单独打开 Zigzag 时，不会再丢掉上次会话的登录状态：之后打开浏览器窗口、会话恢复时，会话 Cookie 和 sessionStorage 也一起恢复，Microsoft 365 这类网站会保持登录。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 嵌套在某个标签页下的最后一个标签页移出后，它的箭头会跟着消失，不会再留在那里点了没反应；把标签页往右拖、嵌套到正上方的标签页下面时，也会显示那条标出层级的线。感谢 [bkonia](https://github.com/bkonia)。([#526](https://github.com/ZigaoWang/zigzag/issues/526))
- 用鼠标或触控板按住后退或前进，滑到列表里的某个网页上松开，又会打开那个网页了，和用手指一样。之前在侧边栏顶部那一行和网页上方的栏里，这样松开没有反应。([#509](https://github.com/ZigaoWang/zigzag/issues/509))
- 固定到地址栏的扩展（比如 1Password）的图标会完整、居中地显示在按钮里。之前按钮画好之后才拿到的图标会有点偏、有点糊。网站控制里的图钉标记也挪到了方块角上，不再盖住图标。
- 1Password 的工具栏图标现在跟着 Zigzag 的工具栏走：在深色空间里，就算 Mac 是浅色模式，它也会显示给深色工具栏用的图标，反过来也一样。
- 在边栏里按住“后退”或“前进”再往下滑，不会再把整个窗口拖走：列表会打开，滑到某个页面上松开就能过去，用鼠标和用手指一样。
- 链接在网页上的 Zigzag Mini 里打开时，按 ⌘T 会先让开 Mini，再打开浏览器的新标签页栏，不会在 Mini 后面操作；边栏里选中的行、输入框和命令栏也保留自己的 Esc，不会被 Mini 抢走。感谢 [Lakeland97](https://github.com/Lakeland97)。([#528](https://github.com/ZigaoWang/zigzag/pull/528))

## [0.9.4] - 2026-11-24

阅读器重新设计，更像 Zigzag 自己的一部分；像 Arc 一样截图，可以截一块区域、一个元素或整个页面；支持接力到 iPhone、iPad 和其他 Mac；⌘Z 可以撤销分屏调整；侧边栏宽度每个窗口都记得；缩放可以按住连续调，也能直接输入；按住 Shift 点链接改用 Zigzag Mini 打开，取代速览；启动时可以选择全新开始；空间有了新的玻璃配色；翻译可以设置总是翻译或从不翻译；设置里的文字更简洁；支持触控屏；还有你的 Zigzag 卡片。

### 新功能
- 在“网站设置”的缩放一行里按住 − 或 + 不放，缩放会继续变化；按住 ⇧ 点按百分比可以直接输入，比如 130%，不用一档一档点过去。直接点按仍然是回到实际大小。([#395](https://github.com/ZigaoWang/zigzag/issues/395))
- 阅读器现在跟 Zigzag 其他地方一个样子了。“宽”会铺满整个窗口（留着页边距），不再卡在一栏窄窄的宽度；“中”还是书本的行长，“窄”稍微再窄一点。窗口够宽时，大图和代码块会伸到页边距里，图片改成居中，不再贴着文字左边。标题没那么粗了，正文开头不再重复一遍作者，文章顶部的网站图标和正文左边对齐，段落间距也统一了。开着阅读器时，地址栏里的阅读器按钮是按下的样子。文章右上角有个 Aa 按钮，往下读时会淡出，往上滚或把指针移到顶部附近时又会出现；点它会在下面打开 Zigzag 自己的面板，和“显示”菜单里的“阅读器文字和颜色”一样，每项都有名字：“文字大小”和网页缩放一样用 − 100% + 调，点百分比恢复；还有“字体”“栏宽”，“颜色”是简单的圆点，跟系统设置里选强调色一样，选中的那个外面有一圈强调色。“自动”一半浅一半深，只带一丝空间的颜色，文字对比度不变。改设置时正在读的那一行会留在原地；打开阅读器时文字会轻轻浮上来，开了“减弱动态效果”就只淡入。([#455](https://github.com/ZigaoWang/zigzag/issues/455))
- 支持接力了，和 Safari 一样。最前面窗口里正在看的网页会出现在你的 iPhone、iPad 或另一台 Mac 上，可以接着看；切换标签页或打开别的网页时也会跟着变。无痕浏览窗口、Zigzag Mini、网页 App、Zigzag 自己的页面、出错页面，以及 Mac 上的文件和 `localhost` 页面都不会接力。把 Zigzag 设为默认浏览器后，从 Safari 或其他设备接力过来的网页会在最前面窗口的新标签页中打开；如果你给这个网站选了空间，就在那个空间打开。是否开启跟随“系统设置 › 通用 › 隔空投送与接力”里的“接力”。([#456](https://github.com/ZigaoWang/zigzag/issues/456))
- ⌘Z 可以撤销对分屏平铺大小的调整：每拖完一次页面之间的分隔线算一步，“重置平铺布局”也算一步；⇧⌘Z 可以重做。切到别的标签页后也能撤销。感谢 [Lakeland97](https://github.com/Lakeland97)。([#435](https://github.com/ZigaoWang/zigzag/issues/435))
- 地址栏在页面上方时，星标放在地址框的末端，可以直接在那里固定页面。和侧边栏的地址栏一样，没有东西可固定的地方不显示星标：Zigzag 自己的页面、新标签页和无痕浏览窗口。感谢 [Lakeland97](https://github.com/Lakeland97)。([#437](https://github.com/ZigaoWang/zigzag/issues/437))
- 截图和 Arc 一样好用了。“文件 › 截图…”（⇧⌘2）、网站设置里的“截图”或命令栏都能进入截图：页面会变暗，指针停在哪块就高亮哪块，点一下就截，超出窗口的部分也能截全；也可以拖一下选一块区域，拖角和边可以调大小、拖中间可以挪位置，按 Return 或“截图”就截下来。“整个页面”和以前的 ⇧⌘2 一样截整页，“可见区域”截屏幕上看到的。按 Esc 或“取消”退出。截好的图会马上拷贝，页面角上弹出一张小卡片，可以存储、共享，也能把缩略图直接拖到别的 App；存储会放进下载文件夹，用网页标题和时间命名。图片跟屏幕一样清晰，缩放和分屏都没问题，除了你存的地方和剪贴板，哪里都不留，无痕浏览窗口也一样。([#457](https://github.com/ZigaoWang/zigzag/issues/457))
- 侧边栏滑出到页面之上时，也可以拖动它的边缘调整宽度，和在窗口里占位置时一样；拖出来的宽度会成为之后每个新窗口的宽度，重启后也一样；连按两下边缘会恢复原来的宽度。([#431](https://github.com/ZigaoWang/zigzag/issues/431))
- 你的 Zigzag 卡片在“Zigzag › 关于 Zigzag”里：上面有你的名字和开始用 Zigzag 的日期。卡片下面可以选卡面：空间颜色、镭射、石墨或纸白，选中的外面有一圈强调色，选好的会记住。卡片会跟着指针转动，光泽也跟着走，点一下可以翻到背面。“存储为图片…”存出清晰的图片，带柔和的阴影，背景透明；“共享…”打开 Mac 的共享菜单。卡片就在你的 Mac 上生成，除非你共享，什么都不会发出去。
- 阅读器多了“空间”颜色：文章用你所在空间的颜色，和边栏同一个颜色，空间是浅色就浅、深色就深，文字和链接的对比度保证读起来轻松。切换空间或改空间颜色时会马上跟着变。([#455](https://github.com/ZigaoWang/zigzag/issues/455))
- 速览现在就是 Zigzag Mini：按住 Shift 键点按链接（或选“在 Zigzag Mini 中打开链接”），它会在你的窗口上方的 Mini 里打开，和从其他 App 打开的链接一样；⌘O 把它移到一个标签页里，就放在你点按的那个标签页旁边，Esc 关闭它。它在这个页面自己的空间和个人资料里打开。从无痕浏览窗口打开时也是无痕的：顶部显示“无痕浏览”，不会记进历史记录。链接右键菜单里的“在速览中打开链接”改成了“在 Zigzag Mini 中打开链接”，入门指南里按住 Shift 键点按的那一步也改成了 Zigzag Mini。
- “启动时”可以选择“全新开始”：默认是“接着上次继续”，选“全新开始”会打开一个新窗口，把上次的会话（包括前进后退历史）留给“历史记录 › 重新打开上次会话”，并且在真正打开网页之前不会保存新会话。感谢 [Lakeland97](https://github.com/Lakeland97)。([#433](https://github.com/ZigaoWang/zigzag/issues/433))
- 翻译用起来和 Chrome、Safari 一样了。网页是别的语言时弹出的提示里多了一个 … 菜单，可以选“总是翻译（这种语言）”“永不翻译（这种语言）”和“永不翻译此网站”。别的语言的网页上，地址栏里有个翻译按钮，点开是同样的选项，外加“翻译”或“显示原文”；网页翻译后按钮保持按下的样子。“设置 › 翻译”里列出总是翻译、永不翻译的语言和永不翻译的网站，每项都能移除；还没有总是翻译的语言时，会提示你用地址栏里的翻译按钮来选。无痕浏览窗口不会把网站存进列表：在那里选“永不翻译此网站”只到窗口关掉为止。
- 新建的空间默认是石板灰：清亮的浅色透明玻璃，桌面会透过边栏显出来，Mac 是浅色时几乎是白色、略偏冷，深色时是深石板色。空间编辑器有十七种玻璃颜色，另外还有纯白：中性的石板灰、岩灰、烟灰；接近白色、只带一点淡淡颜色的雾蓝、露绿、贝壳、兰紫；冷色的蔚蓝、藏青、海沫、松绿、蕨绿；暖色的柠檬黄、珊瑚、红色；还有鸢尾紫和粉色。除了烟灰和藏青，都是浅色的透明玻璃，桌面看得很清楚，不会像蒙了一层灰；烟灰和藏青会让窗口保持深色、文字是浅色，柠檬黄和珊瑚则保持浅色。有几种带自己的质感：岩灰是细细的亚麻纹理，烟灰和珊瑚带一点颗粒感。鸢尾紫、珊瑚和藏青往下会稍微变深。你现有的空间颜色都不变。之前 0.9.4 测试版里用这些颜色的空间会换成更清透的新版本；更早测试版的其他颜色，用“使用默认颜色”会换成最接近的新颜色。
- 有些网站会把 Zigzag 拒之门外，现在可以让它以为你在用别的浏览器。“网站设置”里的“用户代理”可以选默认、Safari、Chrome、Firefox，或者选“自定义…”自己填，页面会用它重新载入。设置对网站的子域名、Zigzag Mini、安装的网页应用和弹出窗口都有效；“设置 › 隐私 › 网站”会列出它，点 × 就能去掉。([#392](https://github.com/ZigaoWang/zigzag/issues/392))
- 边栏里标签页的右键菜单一直有“将标签页静音”，固定标签页和收藏打开时也有，所以可以在标签页出声之前就先静音。之后在这个标签页里打开别的网页、重新载入或者它进入睡眠，都会保持静音。感谢 [bkonia](https://github.com/bkonia)。([#490](https://github.com/ZigaoWang/zigzag/issues/490))
- 设置 › 通用里新增“自动安装更新”，默认开启，关闭后可以一直用现在的版本。Zigzag 仍会检查更新，新版本会显示在更新卡片上：点“更新”会下载并重新启动到新版本，点“跳过”则不再提示这个版本，直到有更新的版本。“检查更新…”仍能找到跳过的版本。感谢 [Lakeland97](https://github.com/Lakeland97)。([#492](https://github.com/ZigaoWang/zigzag/issues/492))
- Zigzag 支持触摸屏，也支持通过“随航”在 iPad 上用手指操作。按住标签页、文件夹、空间或侧边栏空白处，会打开它的菜单。点会打开新窗口的链接，跟用鼠标点一样；点面板或菜单外面会把它关掉。点一下侧边栏的一行，会显示平时只有指针移上去才出现的 × 和其他按钮；调整侧边栏和分屏宽度的细条，以及每行的 ×，手指点在旁边一点也能按到。鼠标和触控板的用法完全不变。
- 更多操作可以用手指完成了。按住标签页、文件夹、收藏或空间，不松手滑到菜单上，在某一项上松手就选中它，在别处松手菜单会留着，可以再点。如果不往菜单上滑，而是往别处移，标签页就会被拿起来，可以调整顺序、放进文件夹、拖到另一个标签页或页面上分屏浏览，或者拖到另一个空间。单指在侧边栏上左右滑可以切换空间，在页面上双指捏合可以显示所有标签页（在某个标签页上张开手指就打开它），在页面上双指左右滑可以后退或前进。鼠标和触控板的用法完全不变。
- 把标签页或固定页面拖到页面上时，预览更清楚了：它会占的那一半或四分之一用空间的强调色标出来，中间有张卡片写着是哪个页面、会在哪里打开，比如“在左侧打开”。卡片会避开指针和手指，标出的区域在各个位置之间平滑移动，拖回页面外就淡出。按分屏页面顶部的条拖动时也一样。
- 在触控屏上可以用手指按住分屏页面顶部的条拖动，把它挪到分屏里的另一个位置，或拖回侧边栏，和用鼠标一样。
- 用手指在窗口顶部、侧边栏空白处或页面上方的栏上连点两下，会像双击一样缩放窗口（或执行 Mac 设置的标题栏双击操作）。在标签页列表的空白处连点两下，会像双击一样打开新标签页。
- 在触控屏上，双指在侧边栏上横扫也能切换空间，和单指一样。
- 在触控屏上，侧边栏隐藏时，单指从窗口边缘往里滑可以把它拉出来。拉出三分之一以上或快速一甩再松手，它就留着，直到你点一下页面、选一个标签页，或者在页面上把它滑回去；不然就会滑回去。全屏时也一样。页面上方栏里的侧边栏按钮，点在它旁边一点也能按到。
- 隐藏的元素可以一个一个恢复了。在“网站设置”里点“已隐藏 3 个”这一行，会列出这些元素，最新的在最上面，每个都有一个简短的名字，下面用代码字体显示它的选择器，点 × 就会马上在网页上重新显示它；“全部恢复”在列表最后。名字取自隐藏时元素自己的说明，比如它的标签“Cookie notice”或标题“订阅我们的新闻”；之前隐藏的元素或者什么都没写的元素，就用选择器起名，比如 div.cookie-banner。“设置 › 隐私 › 网站”的“已隐藏的元素”下面也会列出同样的元素，先显示最新的五个，同样可以点 × 恢复。无痕浏览窗口里的列表只属于那个窗口。感谢 [Lakeland97](https://github.com/Lakeland97)。([#498](https://github.com/ZigaoWang/zigzag/issues/498))
- 在触控屏上，侧边栏隐藏时，点一下红绿灯所在的左上角，红绿灯会和侧边栏按钮一起出现，几秒后淡出。点这个按钮，侧边栏就会在窗口里显示，和点侧边栏按钮一样；从它往右拖，侧边栏会跟着手指走。分屏时，这个按钮在最上面那个分屏的顶部条里，就在“后退”前面。其他时候页面上不会有东西挡着，鼠标和触控板用起来和以前一样。
- 在触控屏上，点一下已打开的收藏会显示它的 ×，点一下「标签页」标签会显示「清除」，就像用指针悬停一样。

### 修复
- 纯色空间里把边栏设为悬停时显示，120 Hz 屏幕上不再一顿一顿的了。悬停时滑出的边栏是一块玻璃卡片，在纯色空间里它用的是液态玻璃；边栏收起时这块玻璃仍留在窗口里，而窗口里只要有液态玻璃，整个窗口在 ProMotion 屏幕上就只能每秒上屏 80 次，所以藏起边栏时网页一顿一顿的，固定显示边栏时反而流畅。现在纯色空间里的边栏改用磨砂玻璃滑出，和磨砂空间里一样，看起来相同，而且保持屏幕的完整刷新率。透明空间里仍是液态玻璃。([#394](https://github.com/ZigaoWang/zigzag/issues/394))
- 分屏收藏的 × 不会再盖住页面的图标了。它在方块的角上，点它会卸载所有页面。
- 在 Zigzag Mini 里点“在…中打开”（⌘O）后，Zigzag 会带着这个网页来到最前面；当前桌面上有浏览器窗口时就放进那个窗口。以前窗口可能留在其他 App 后面或另一个桌面上。
- 鼠标指向边栏里分屏浏览的那一行时，不会再冒出 Mac 自带的灰色提示框显示页面标题了。改成显示 Zigzag 自己的悬停卡片。
- 设置里说得更少：只是在重复标题的说明文字都去掉了，留下的说明都在讲后果或提醒；以前用不同说法问同一个问题的选项，现在只用一种说法。扩展的网站访问权限里，“在你点按它时”改成“点按时”。([#448](https://github.com/ZigaoWang/zigzag/issues/448))
- 地址栏在没有东西可固定的地方不再显示星标：Zigzag 自己的页面（设置、历史记录、归档）、新标签页和无痕浏览窗口。以前它会灰着留在那里，现在旁边固定的扩展会占用它的位置。感谢 [Lakeland97](https://github.com/Lakeland97)。([#442](https://github.com/ZigaoWang/zigzag/issues/442))
- 来自 Chrome 网上应用店或 Firefox 附加组件的主题，以及用“从文件夹安装”选的主题文件夹，不会再被安装。Zigzag 不使用浏览器主题，所以会直接说明，并提示可以改空间的颜色；以前会把主题当成扩展装上，装好后什么也不做。在应用店的主题页面上点提示栏的“添加”，也只显示这一行说明，不再出现“重试”按钮，因为重试也只会得到同样的结果。感谢 [Lakeland97](https://github.com/Lakeland97)。([#454](https://github.com/ZigaoWang/zigzag/issues/454))
- 翻译很长的网页不会再在 45 秒后放弃了。屏幕上看得到的部分先翻，翻好一段就换上一段，提示里会显示翻到多少了；只有连续 45 秒什么都没翻出来才会报错。感谢 [orisred](https://github.com/orisred)。([#465](https://github.com/ZigaoWang/zigzag/issues/465))
- 红黄绿按钮和旁边的按钮现在正好在窗口顶部和地址栏中间，上下留白一样，不再偏下。
- 为了修好 macOS 26 上 Mac 的密码列表，Zigzag 会在你的 Mac 上记一份很小的步骤日志，绝不记你的登录信息，放在 ~/Library/Logs/Zigzag/passwords.log。“帮助 › 报告问题”会附上它。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 轻扫后退或前进时，箭头不会再扫到一半就变成实心，手指一停又变回空心。现在只有扫得够远箭头才会变实心，手指停住不动时箭头保持原样。手指还在移动时快速一扫松手，照样会后退或前进。感谢 [frarees](https://github.com/frarees)。([#377](https://github.com/ZigaoWang/zigzag/issues/377))
- 空间编辑器里的色块，鼠标移上去不再放大，只显示一圈淡淡的边，和阅读器里一样。([#455](https://github.com/ZigaoWang/zigzag/issues/455))
- 在“显示所有标签页”里，卡片滚到搜索框下面时会出现一条细线，不会再像被硬切掉一样。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- “新功能”里，下面还有内容时按钮上方会出现一条细线，往下滚后标题下面也会有，说明文字不会再被硬切掉。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 查找栏的关闭按钮和其他所有 ✕ 按钮现在跟旁边的按钮对齐了，不会再低半个点。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 下载更新时，边栏里那张卡片左右两边的边距现在一样了。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 欢迎窗口里只需要选“是/否”的那几步现在放在窗口中间了，底部按钮上方不会再空一大块。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 在 GitHub（已登录）这类较重的网页上，120 Hz 屏幕的滚动流畅了。从 0.9.3 beta 4 起，网页被设成每秒最多画 120 次；较重的网页来不及每 8 毫秒画完一次，滚动就在每秒 60 步和 120 步之间来回跳，看起来一顿一顿的，轻的网页则跟得上。现在网页按 WebKit 和 Safari 的方式绘制，稳定在每秒 60 次，滚动本身照样按屏幕的完整刷新率移动，在同一个网页上实测流畅。想换回完整的绘制速率，可以在“设置 › 开发者 › 功能标志”里关掉 Prefer Page Rendering Updates near 60fps。感谢 [FammasMaz](https://github.com/FammasMaz)。([#394](https://github.com/ZigaoWang/zigzag/issues/394))
- 全屏时，关闭、最小化和全屏按钮跟着菜单栏一起出现，下面有工具栏或边栏时不再有自己的灰色条，只有网页在下面时才有背景。感谢 [Lakeland97](https://github.com/Lakeland97)。([#469](https://github.com/ZigaoWang/zigzag/issues/469))
- Zigzag Mini 里也能翻译网页了，在“显示”菜单或页面的右键菜单里选，提示会显示在 Mini 上。
- OldTwitter 在 x.com 上的图标和字体能正常显示了：扩展自己的文件现在按 Zigzag 的地址读取，网站的安全策略允许这个地址，所以它的图标字体、加载图片、列表图标和标签页图标不再显示成空白方块。引用推文里的视频会就地播放，点它的控制按钮会播放或暂停视频；点按引用推文的其他地方只会打开它自己的内容。感谢 [datarip](https://github.com/datarip)。
- 截取区域时只点一下不拖动，Zigzag 不会再意外退出了。
- ⇧⌘C 在所有网站上都会复制网页链接，和 Arc 一样。以前在 GitHub 的文件页面上，因为 GitHub 也用这组快捷键复制文件原文，按下去复制的是文件内容。
- 开着“退出前询问”时，只有按退出的快捷键才会询问，和 Chrome 一样：⌘Q，或者你在“设置 › 快捷键”里给“退出 Zigzag”设的按键。从菜单里选“退出 Zigzag”或在程序坞里选“退出”会直接退出。还有文件在下载时退出仍然会询问。感谢 [Lakeland97](https://github.com/Lakeland97)。([#441](https://github.com/ZigaoWang/zigzag/issues/441))
- Zigzag 自己的页面，比如设置、历史记录和归档，不能再拖进“已固定”、拖到固定的文件夹或网页上，或者拖进收藏，和 ⌘D、星标一样。标签页会留在原处。标签页的菜单和命令栏里也不再为它们提供“固定标签页”和“添加到收藏”。感谢 [Lakeland97](https://github.com/Lakeland97)。([#472](https://github.com/ZigaoWang/zigzag/issues/472))
- 收藏很多时，空间名称不会再被挤到边栏底部压住底栏，标签页也不会看不见了。收藏最多占边栏一半的高度，再多就在原地滚动；拖着标签页或收藏靠近收藏区的上下边缘时也会自动滚动。
- 更多地方的同类按钮长得一样了。图标选择里的“选取图像…”和“使用网站图标”换成了其他面板用的柔和胶囊按钮，文字和搜索框对齐。“设置 › 下载”里规则和文件类型的垃圾桶，鼠标指到那一行才出现，和扩展、个人资料一样。填写密码的菜单，当前行的高亮和 Zigzag 其他菜单一样。
- 三页和四页的分屏浏览也能固定了，而且会完整回来：打开固定项、重启之后、取消固定和按 ⌘Z 时，每一页都在原来的位置。固定的分屏浏览那一行和标签页列表里的样子、用法都一样：每一页都有自己的 ×，和标签页的分屏浏览一样，点它只卸载那一页。三页或四页的固定分屏浏览可以用“从分屏浏览中移除”拿出其中一页，菜单里不管几页都写“固定分屏浏览”和“取消固定分屏浏览”。
- 固定的分屏现在也能靠拖动加页面、拆出页面，和标签页的分屏一样。把标签页或固定的网页拖到它那一行的左半边或右半边，就会成为第三页或第四页，停在上面时会亮出它要占的那一半；已经四页时只会移动这一行。按住某一页上方的地址栏拖出来：放在固定的网页之间，它单独留在“已固定”里；放到标签页之间，它就变成标签页。剩下的页面还是一个固定的分屏，只剩一页时就是单独的固定网页。每一步都能用 ⌘Z 撤销。
- Zigzag 更多地方看起来、用起来都一样了。命令栏里选中的结果和设置里一样是一层浅浅的底色。空间规则的匹配方式说明在 Zigzag 自己的面板里打开，按 Esc 或点外面就会关上。“显示所有标签页”的搜索框打字时会显示强调色的边框，和其他搜索框一样。搜索没有结果时只说一句，比如“没有与“x”匹配的标签页。”，在设置、显示所有标签页、图标选择、密码、历史记录和归档里位置都一样。新手引导、欢迎页、导入、密码菜单和显示所有标签页用的按钮和 App 其他地方一样，密码菜单的高亮也会像其他菜单一样在行之间滑动。
- 开着“退出前询问”时，在没有拉丁字母的键盘布局（比如俄语或希腊语）下按 ⌘Q 也会询问了，以前会直接退出。([#441](https://github.com/ZigaoWang/zigzag/issues/441))
- 有网站访问权限的扩展，带着自己的请求头、不带 Cookie 去访问这个网站时能连上了，比如 Litewarden 这类连自建 Vaultwarden 的密码管理器。这种请求现在由 Zigzag 替它发出，不带你的 Cookie；以前服务器不返回 CORS 头就会失败。感谢 [Kronight](https://github.com/Kronight)。([#478](https://github.com/ZigaoWang/zigzag/issues/478))
- 全屏时拖动边栏、页面上方的栏或分屏页面顶上那条的空白处，窗口不会再跟着移动了；不是全屏时还是可以拖动窗口。感谢 [liverHawk](https://github.com/liverHawk)。([#483](https://github.com/ZigaoWang/zigzag/issues/483))
- 装了 uBlacklist 这类在很多网站上运行大脚本的扩展时，启动 Zigzag 不会再占满几 GB 内存和交换空间了。WebKit 以前会为脚本运行的每个网站各存一份，每个页面进程和扩展进程里都有，uBlacklist 1 MB 的脚本加上 193 个 Google 网站，最多用到 17 GB。现在 Zigzag 像 Safari 一样让 WebKit 每个脚本只存一份。感谢 [Kronight](https://github.com/Kronight)。([#485](https://github.com/ZigaoWang/zigzag/issues/485))
- 在 macOS 26 上，从 Mac 的“密码”列表里选一个登录信息，应该会把用户名和密码都填好。macOS 26 只会填 Zigzag 盖在网页上的那个隐藏密码栏，从不填旁边的用户名栏，所以现在两个栏位用同一种类型，并且会稍等一下，接住密码之后才到的用户名。如果只拿回了密码，光标会停在空着的用户名栏里，直接输入就行。感谢 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 网页上重复出现的文字（比如页眉和页脚里重复的菜单）只翻译一次；已翻译过的文字在退出 Zigzag 前会直接显示，同一网站的下一个网页翻得更快。感谢 [orisred](https://github.com/orisred)。([#465](https://github.com/ZigaoWang/zigzag/issues/465))
- 每个其他语言的网页都会提示翻译，而不只是网站的第一个网页。用 × 关掉提示后，这个窗口开着期间该网站不再提示。
- 已翻译的网页重新载入后，“翻译”会重新翻译，而不是当作“显示原文”。
- 网页翻译期间，地址栏的翻译按钮会显示为强调色。
- 从“保持在最前面”的窗口打开的弹出窗口会出现在它上面，并同样保持在最前面，不会被挡在后面。从全屏 App 上方的 Zigzag Mini 打开时，也会出现在那个 App 上面。
- 在网页里点按或按键后，网页紧接着打开的弹出窗口会直接打开，不再询问去哪里打开，Zigzag Mini 里也一样。跳转到的新网页不会沿用你在上一个网页里的点按。
- 管理会话或标签页的扩展能看到你关掉的标签页和窗口了。有 sessions 权限的扩展会拿到“历史记录 › 最近关闭”里能恢复的那些，最新的在前，也能用同样的方式重新打开；无痕浏览窗口里的从不出现。([#486](https://github.com/ZigaoWang/zigzag/issues/486))
- 文件夹或空间里的固定页面一下子换了顺序（而不只是挪了一个）时，以及从别的浏览器导入书签开始和结束时，扩展都会收到通知，可以等导入完再处理，不用每加一个书签就反应一次。([#487](https://github.com/ZigaoWang/zigzag/issues/487))
- 扩展给还没运行内容脚本的标签页发消息时，现在会和 Chrome 一样收到“Could not establish connection. Receiving end does not exist.”错误，扩展就能注入脚本后重试，而不是收不到回应一直等着。内容脚本或扩展页面发出的消息如果扩展里没有任何地方在监听，也会这样报错。有监听器收到但没有回复的消息仍然返回空结果，不报错。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- `chrome-extension://` 地址现在和 Chrome 一样会打开对应扩展的页面：在地址栏里输入、由扩展自己打开，或从扩展自己的页面里点过去都可以，比如 Hotspot Shield 的欢迎页和设置页。没有安装的扩展的地址会马上说明，不再先停在空白标签页上；网站上指向这种地址的链接仍然打不开。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 要设置代理的 Firefox 扩展（.xpi），比如为 Firefox 做的 VPN，现在会在安装确认和“设置 › 扩展”里说明：用 Firefox 的代理 API 设置代理在 Zigzag 里无法使用。Zigzag 没有可以运行这个 API 的地方，所以这类扩展在这里没法让页面走它的服务器。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 扩展发出的请求如果正文是字节、自己没有标明类型，由 Zigzag 代发（为了带上网站的 Cookie 或绕过 CORS）时，不会再被标成表单数据了。它现在和 Chrome 一样带着扩展请求本来的类型，读取类型的服务器不会再把原始字节（比如 protobuf 格式的登录请求）当成表单。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 扩展在你使用时请求访问某个网站（比如 uBlacklist 添加订阅、启用规则集订阅链接时），Zigzag 会像 Chrome 一样先弹出确认。允许后扩展就能访问这个网站，重启后也一样；不允许就告诉它被拒绝。以前不问就直接拒绝，所以它的按钮点了没反应。感谢 [Kronight](https://github.com/Kronight)。([#489](https://github.com/ZigaoWang/zigzag/issues/489))
- 从 Arc 导入时，你固定的分屏浏览还是分屏浏览，不管在“已固定”顶层还是文件夹里，不再拆成一个个单独的页面。嵌套超过八层的文件夹里的页面会放进第八层，不会再丢掉。再导入一次，之前导入进来、还挨在同一个文件夹里的页面会重新组成分屏浏览；你挪过的页面不会动。感谢 [evannotfound](https://github.com/evannotfound)。([#391](https://github.com/ZigaoWang/zigzag/issues/391))
- Mac 切换到深色，或者网站的深色网页设置改了的时候，正在载入的网页现在会用新的样子打开。以前打开新网站的网页收不到这个变化，会一直是浅色，要刷新或点个链接才变过来。
- 在别的网站里嵌入的视频上点“在 YouTube 上观看”，现在会和点 YouTube 链接一样，在你给 YouTube 选的空间中打开，不再留在当前空间。其他嵌入内容里会新开标签页的链接也一样，网页自己的弹窗仍然留在原处。感谢 [retorquere](https://github.com/retorquere)。([#286](https://github.com/ZigaoWang/zigzag/issues/286))
- 回到某个空间时，YouTube 视频不会再直接带声音播放了。标签页自己重新载入时，比如它进入了睡眠、页面停止了，或是 Zigzag 重新打开后恢复的，现在有声音的内容会等你点播放，和 Safari、Chrome 一样。你自己打开的网页仍会自动播放，正在播放的标签页切走再切回来也会继续播放。感谢 [retorquere](https://github.com/retorquere)。([#493](https://github.com/ZigaoWang/zigzag/issues/493))
- 点分屏标题栏上的“交换”后，两边的页面会马上换位置。之前只有侧边栏那一行换了，屏幕上的页面要等再点一下才换，这时点一边可能会选中另一边的页面，⌘F 的查找栏也会出现在一边、却在另一边搜索。
- “设置 › 通用 › 启动时”的选项改成和其他设置一样的说法：“接着上次继续”或“打开一个新窗口”。感谢 [Lakeland97](https://github.com/Lakeland97)。([#494](https://github.com/ZigaoWang/zigzag/issues/494))
- 在安装成 App 的网站（比如 Gmail）里点开新标签页的链接，会在浏览器里打开，不会再替换掉 App，网站先经过自己的跳转页也一样。指向 App 自己页面的链接还是在 App 里打开。感谢 [retorquere](https://github.com/retorquere)。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 重启后恢复的标签页和从睡眠中唤醒的标签页，现在显示网站此刻的页面。以前会显示 Zigzag 上次载入时的样子，不管隔了多久，所以网站的主题或登录状态变过之后（比如 GitHub 设成了深色主题），要重新载入才对。
- 把标签页刚拖过侧边栏到页面上时，如果页面正提示可以在那里打开，不会再跳到下一个空间。
- 打开“设置 › 标签页 › 离开 Zigzag 时显示小播放器”后，切到另一块显示器、而视频所在的窗口还显示在原来的显示器上时，视频会留在页面里；等这个窗口被挡住、最小化、隐藏或那块显示器换了桌面，才会移到小播放器。感谢 [Lakeland97](https://github.com/Lakeland97)。([#496](https://github.com/ZigaoWang/zigzag/issues/496))
- 切换空间或标签页时，如果新页面地址栏里的按钮更少，地址不会再闪一下被截断的名字（比如“…eloper.apple.com”）。
- 用手指在标签页、空间的圆点或侧边栏边缘上连点两下，现在会像双击一样：重命名标签页、编辑空间、恢复默认宽度。
- 设成“从不翻译”的语言或网站，地址栏里不会再显示翻译按钮。想翻译时仍可以用“显示 › 翻译网页”。
- 网站自己打开弹出窗口时（比如“使用 Google 账号登录”的窗口），Zigzag 询问里的填色按钮现在点一下就按上面写的位置打开，按 Return 也一样。以前点它只会展开列表，就算要的就是它显示的那项，也得点两次。其他位置在旁边箭头的菜单里，还是点一下就行。
- “显示 › 分开标签页”的快捷键改成 ⌃⌘\，不再和 1Password 全局使用的 ⌥⌘\ 冲突。你在“设置 › 快捷键”里自己设的键不变。
- 侧边栏里每个标签页、固定页面和空间的菜单都会显示快捷键，不再只有当前那个才显示。
- 全应用的用词统一了：“选取”“自定”“App”“网站设置”在每个地方都是同一种说法，入门引导里选菜单项也改说“选取”。
- 菜单和按钮的名字、快捷键都统一了：固定页面和收藏的“拷贝链接”“取消固定标签页”“移到标签页”会显示快捷键，选中多行时“关闭”显示 ⌘W，网站设置和 Zigzag Mini 的提示会跟着你在“设置 › 快捷键”里改的键走，命令栏里写成“设置…”和菜单栏一样，不能固定的页面上菜单栏的“固定标签页”会变灰。
- 不管从哪里改，地址栏和菜单显示的状态都保持一致。从标签页菜单、拖动或 ⌘Z 固定或取消固定页面，星标会立刻跟着变。在“设置”和“历史记录”页面上，“文件 › 固定标签页”和“将标签页固定到文件夹…”变灰，和星标不显示保持一致。阅读器开在分屏浏览的另一页上时，阅读器按钮保持按下。在设置里改了快捷键，按钮的提示马上显示新键，Zigzag Mini 里也一样。在一个窗口里选了“总是翻译”或“从不翻译”，其他窗口的翻译按钮和“设置 › 翻译”会马上更新。网站设置一关上，“设置 › 隐私”就会列出这个网站的选择。分组里有“设置”页面时，组里的标签页仍然可以从菜单添加到收藏。
- 滚动 PDF 时，页面边缘刚好露出一丝的那一刻可能让 Zigzag 退出，现在修好了。感谢 [ldhieu](https://github.com/ldhieu)。([#507](https://github.com/ZigaoWang/zigzag/issues/507))
- 侧边栏里分屏的菜单项改叫“分开标签页”，和“显示”菜单、命令栏一致，不再叫“结束分屏浏览”。

## [0.9.3] - 2026-11-21

来自其他 App 的链接会在 Zigzag Mini 中打开；网站可以有自己的图标；空间编辑器更清爽；更新卡片会显示进度；每个网站的设置都能单独修改；已固定的文件夹可以全部在标签页中打开；清除 Cookie 时可以保留你选的网站；同一网站的不同路径可以归到不同空间；可以手动让页面休眠；可以在设置里检查扩展更新；你允许的扩展可以在无痕窗口里运行；支持 Firefox 扩展；扩展可以用地址栏关键词；分屏的页面大小可以自由调整；可以在地址栏直接固定页面；侧边栏的右键菜单都换成了 Zigzag 自己的菜单；另外修复了分屏浏览、像 Chrome 一样关闭和重新打开标签页、120 Hz 下的滚动、“密码”列表、切换标签页的快捷键、扩展的网站访问权限、全屏、通行密钥、Proton Pass、Passbolt、YouTube 上 ⌘ 点击、固定分组、GitHub 上的查找等问题。

### 新功能
- 运行脚本的下载规则会在网页上显示进度：运行时显示“正在运行脚本”，结束后显示“脚本运行完成”或“脚本运行失败”，并附上脚本最后输出的一行，规则不会再悄悄运行。把链接交给 App、下载工具或默认浏览器的规则，成功后每次打开 Zigzag 会提示一次。感谢 [Lakeland97](https://github.com/Lakeland97)。([#307](https://github.com/ZigaoWang/zigzag/pull/307))
- 网站可以有自己的图标。在“网站设置”的 ⋯ 菜单里选“更改网站图标…”，会打开和标签页一样的图标选择，有符号、表情符号和“选取图像…”，这个网站的所有标签页、固定标签页、收藏和历史记录都会用它。标签页自己的图标仍然优先，“使用网站图标”可以换回网站原来的图标。“设置 › 隐私 › 网站”会列出它，可以忘掉；在无痕浏览窗口里设置的只到窗口关闭为止。感谢 [bkonia](https://github.com/bkonia)。([#310](https://github.com/ZigaoWang/zigzag/issues/310))
- “设置 › 隐私 › 网站”里，给一个网站做的每个选择各占一行，用的是和网站设置里一样的控件，每行都有一个 ×，只忘记那一项，不再是一句话加一个“忘记”。JavaScript 和扩展现在放在网站设置的“权限”页，和摄像头等放在一起；给某个网站关掉扩展会按个人资料分别记住。感谢 [Lakeland97](https://github.com/Lakeland97)。([#311](https://github.com/ZigaoWang/zigzag/issues/311), [#312](https://github.com/ZigaoWang/zigzag/issues/312), [#313](https://github.com/ZigaoWang/zigzag/issues/313), [#314](https://github.com/ZigaoWang/zigzag/issues/314))
- 空间编辑器更简单了。一排色块里有“使用默认颜色”（空间创建时的颜色）、六个预设、空间的背景图像和“自定”，想要自己的颜色时点“自定”，下面会展开色轮和“明暗”。“效果”在色块下面，“个人资料”移到最下面，只占一行，鼠标停在上面会说明个人资料的作用。背景现在也是一个色块：点按它选取图像，点角上的 × 去掉图像。
- “设置 › 扩展”里每个扩展的下面都有“网站访问权限”：在所有网站上、在你点按它时或在特定网站上，特定网站会列出来，可以添加和移除。它和地址栏旁扩展菜单里的“网站访问权限”是同一个选项。感谢 [git-bhanu](https://github.com/git-bhanu)。([#324](https://github.com/ZigaoWang/zigzag/issues/324))
- Raindrop.io 等只在需要时才申请网站权限的扩展，在“网站访问权限”里选“在所有网站上”后就能正常使用。之前这个选项实际上没给它们任何网站的权限，它们访问自己服务器的请求都会被拦下，Raindrop 看起来像坏了或没登录。没选之前，菜单也不再显示它已选中。感谢 [git-bhanu](https://github.com/git-bhanu)。([#324](https://github.com/ZigaoWang/zigzag/issues/324))
- AI 应用可以用 `snapshot` 像读屏软件那样查看网页，并按引用操作找到的内容：每个链接、按钮、栏位和菜单都有一个像 `e12` 这样的简短引用，`click`、`type`、`scroll` 和 `press_key` 都可以用它，不必再去猜 CSS 选择器。引用只代表某个元素当时的样子，所以网页改动了它或重新载入后，应用会被告知重新查看，而不会点到别的东西。快照只包含网页上看得到的内容：网页对你隐藏的文字不会出现，按钮按它显示的文字命名（只显示一个符号时，比如 ×，则按它的标签命名），指向其他网站的链接和混用不同字母的词会被标出，网页的文字都放在引号里，不会被当成 Zigzag 自己的话。目标被别的东西挡住时（就像 Cookie 横幅挡住你一样），点按会被拒绝；`type` 和 `press_key` 也不会再使用已停用或键盘无法进入的栏位。现在任何工具都不会给出银行卡信息、一次性验证码之类的内容，规则和 Zigzag 不为休眠的标签页保存它们时一样；由你保存的资料填写的内容，在应用自己键入之前只会显示为“已填写”。([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- 右键点按已固定的文件夹，菜单里有“全部在标签页中打开”，会按顺序打开它和其中文件夹里的所有已固定标签页，并显示第一个。超过 10 个会先问你，⌘Z 可以再把它们关掉。里面还有文件夹时，菜单里还有“全部展开”和“全部折叠”，一次展开或折叠整个文件夹树。感谢 [mrfragger](https://github.com/mrfragger)。([#343](https://github.com/ZigaoWang/zigzag/issues/343))
- 可以为你选择的网站保留 Cookie。“清除 Cookie…”会让你在其他所有网站上退出登录，这些网站则不受影响；打开“设置 › 隐私”中的“退出 Zigzag 时清除 Cookie”后，每次退出都会清除其余网站的 Cookie。在网站设置中打开“保留 Cookie”，或在“设置 › 隐私”中添加网站；一个网站同时包括 http、https 和所有子域名。感谢 [mrfragger](https://github.com/mrfragger)。([#334](https://github.com/ZigaoWang/zigzag/issues/334))
- 用到 Hyper 键（⌃⌥⇧⌘ 一起按）的快捷键，在“设置 › 快捷键”、命令栏和录制快捷键时只显示一个 ✦ 键帽，不再列出四个修饰键。在设置里搜“hyper”也能找到。感谢 [JonasNowak](https://github.com/JonasNowak)。([#352](https://github.com/ZigaoWang/zigzag/pull/352))
- 可以直接在页面上固定。地址栏右端的星标会把当前页面固定到所在空间“已固定”的末尾，页面已固定时星标是实心的；再点一次会取消固定，和 ⌘D 一样。链接的右键菜单在“打开链接”各项下面有“固定链接”，不用打开就能固定链接，名称取自链接文字。按住 ⇧ 点按星标、“固定链接”或标签页的“固定标签页”，或按 ⇧⌘D（“文件 › 将标签页固定到文件夹…”），可以选择“已固定”顶部、该空间里的文件夹或新建一个，并给页面命名。标签页分组和分屏浏览会作为一个整体固定和移动：选择位置的面板会写“固定分组”或“固定分屏浏览”，分组放进文件夹时会作为自己的文件夹放进去，里面的标签页都在。“已固定”提示改用星标，并有一个菜单，可以把页面移到文件夹、“已固定”顶部或收藏，或者取消固定；即使你切换了空间，它也会在页面固定时所在的空间里移动，每次移动都可以用 ⌘Z 撤销。无痕浏览窗口里不会固定任何东西，所以那里没有“固定链接”。命令栏里的固定命令也改用星标。([#326](https://github.com/ZigaoWang/zigzag/issues/326))
- 同一网站的不同路径可以在不同空间中打开，比如 github.com/org1 在“工作”中打开，github.com/org2 在“个人”中打开。“设置 › 空间”里的规则从上往下排，用第一条匹配的规则。点按规则即可编辑，右键点按可启用或停用，拖动可调整优先级。如果一条规则覆盖了另一条，两条规则都会显示提示。路径不区分大小写。地址可以带端口输入，如 localhost:3000，规则会用于这个网站的所有端口。原来设好的网站会变成规则，仍然在原来的空间中打开。感谢 [pyoio](https://github.com/pyoio)。([#289](https://github.com/ZigaoWang/zigzag/issues/289))
- “设置 › 外观 › 边栏大小”新增“自定”：选它以后，用 − 和 + 把边栏设成 80% 到 150%，点按百分比会回到 100%。感谢 [Lakeland97](https://github.com/Lakeland97)。([#361](https://github.com/ZigaoWang/zigzag/issues/361))
- 网站要打开 App 时，提示会说清楚是谁在请求（“app.slack.com 想要打开 Slack App。”），“取消”和“打开 Slack”放在右边，“仅此一次”菜单换成了“始终允许”复选框。其他网站请求也改用“记住对此网站的选择”复选框，窗口太窄时按钮会竖着排，不会被截断。
- 边栏的右键菜单更短了，而且各处的顺序都一样。只属于这一行的操作放在最前面：固定标签页离开了原来的页面时，有“回到固定的页面”和“将当前页面设为固定页面”；分屏浏览里有“结束分屏浏览”，三四个页面的分屏浏览里还有“从分屏浏览中移除”，只移走这一个页面。接下来是页面本身、放在哪里、在哪里显示、名称和图标，关闭放在最后。“移到”把新建窗口、Zigzag Mini 和你的空间放在同一个列表里，“添加到分组”和“添加到文件夹”的第一项是新建，用不上的项目直接不显示，不再变灰，当前的标签页会显示快捷键。在分屏浏览那一行的某一半上点按右键，会显示那个页面的菜单。“翻译网页”在“显示 › 翻译网页”、“网站设置”和网页自己的菜单里，不再放在标签页的菜单中。感谢 [Lakeland97](https://github.com/Lakeland97)。([#327](https://github.com/ZigaoWang/zigzag/issues/327))
- 安装为 App 的网站，工具栏右端多了“网站设置”按钮，和 Zigzag Mini 里的一样。点开是和浏览器窗口里一样的面板，针对这个 App 的网页：权限、各项开关、缩放和深色网页、扩展，还有带“清除 Cookie 和数据”的 ⋯ 菜单。改的是这个网站的设置，所以浏览器窗口里这个网站的标签页也会跟着变。扩展的弹出窗口仍然只能从浏览器窗口打开，所以在这里点按扩展会显示它的菜单。感谢 [Lakeland97](https://github.com/Lakeland97)。([#356](https://github.com/ZigaoWang/zigzag/issues/356))
- 扩展可以在无痕浏览窗口中运行了，前提是你允许。在“设置 › 扩展”里，打开某个扩展下面的“允许在无痕浏览窗口中使用”；在你打开之前，所有扩展默认都是关着的。允许之后，它在无痕浏览窗口里和在普通窗口里一样能用，也能看到无痕浏览窗口的标签页和下载；其他扩展仍然看不到任何无痕浏览的内容，无痕浏览窗口也照样不保留历史记录。([#353](https://github.com/ZigaoWang/zigzag/issues/353))
- “折叠所有文件夹”和“展开所有文件夹”可以一次折叠或展开一个空间里所有的固定文件夹。在固定标签页上方空间名称的右键菜单里，以及“显示”菜单里。感谢 [mrfragger](https://github.com/mrfragger)。([#343](https://github.com/ZigaoWang/zigzag/issues/343))
- 弹出窗口在“保持置顶”旁边多了“拷贝链接”和“在新标签页中打开”。点“在新标签页中打开”或按 ⌘O，页面会在打开它的窗口里变成一个标签页，放在它登录时所用资料的空间里，弹出窗口随之关闭；登录用的弹出窗口不会自己变，除非你把它移过去。点按地址会选中完整地址方便拷贝，右键点按地址有“拷贝链接”。重新载入、查找、缩放、前进后退、⇧⌘C 和网页检查器在弹出窗口里也能用了。
- “设置 › 外观”里的“边栏放在右侧”开关换成了“边栏位置”菜单，可以选左侧或右侧，一眼就知道边栏在哪边。“显示 › 将边栏移到右侧”和“将边栏移到左侧”照旧。感谢 [Lakeland97](https://github.com/Lakeland97)。([#360](https://github.com/ZigaoWang/zigzag/issues/360))
- “设置 › 通用”里每个已安装的 App 都多了一个“打开”按钮，就在“在‘访达’中显示”前面。和点按它的程序坞图标一样，会打开这个 App；窗口已经开着的话就把它带到前面。感谢 [Lakeland97](https://github.com/Lakeland97)。([#355](https://github.com/ZigaoWang/zigzag/issues/355))
- 边栏的边缘和分屏页面之间的分隔线更容易抓住了：指针在分隔线两侧几个点内就能拖动，并显示调整大小的指针，边栏里标签页行旁边的空白处也算在内。覆盖在网页滚动条上的部分更少，拖动时分隔线从原来的位置开始移动，不会一下跳到指针那里。感谢 [Lakeland97](https://github.com/Lakeland97)。([#362](https://github.com/ZigaoWang/zigzag/issues/362))
- 标签页的右键菜单里多了“让页面休眠”，“文件”菜单里也有，作用于当前标签页。它会像 Zigzag 自动休眠那样让页面休眠：页面被释放，浏览到的位置会保留，点按标签页就会重新载入。选中多个标签页时显示为“让 3 个页面休眠”。正在播放声音、通话中、在小播放器里播放或者有你输入的文字的页面不会休眠，会提示原因。标签页会显示休眠时的虚线圈，悬停卡片会写明是你让它休眠的。让当前标签页休眠时，会切回你之前看的那个标签页；让分屏里的一个页面休眠时，它会离开分屏，你留在另一个页面上。感谢 [Lakeland97](https://github.com/Lakeland97)。([#342](https://github.com/ZigaoWang/zigzag/issues/342))
- “设置 › 扩展”里多了“检查更新”按钮。点一下就会马上检查所有来自 Chrome 网上应用店的扩展，不用等每天一次的自动检查，检查完会告诉你结果：都是最新版本、更新了几个，或者有几个没能检查。要求更多权限的更新还是和以前一样等你批准，只有一个这样的更新时，会直接打开它的查看窗口。([#406](https://github.com/ZigaoWang/zigzag/issues/406))
- “设置 › 标签页 › ⌃Tab 切换到”可以选 Control-Tab 的作用：“最近用过的标签页”，也就是和以前一样按最近使用排列的切换器；或者“边栏里的下一个标签页”，像 Chrome 一样沿边栏往下走，⌃⇧Tab 往上。([#403](https://github.com/ZigaoWang/zigzag/issues/403))
- 可以从文件安装 Firefox 扩展了：在“设置 › 扩展 › 从文件安装…”里选 **.xpi** 文件，这个按钮以前叫“从文件夹安装…”，文件夹照样能选。扩展用的是 WebKit 自带的 `browser` API，和 Chrome 扩展一样，另外补上了 Firefox 的 `runtime.getBrowserInfo`。容器这类 Firefox 独有的 API 暂不支持。Firefox 扩展不会自动更新。感谢 [Lakeland97](https://github.com/Lakeland97)。([#277](https://github.com/ZigaoWang/zigzag/issues/277))
- 在 addons.mozilla.org 上点“添加到 Firefox”就能装扩展：Zigzag 会先用商店公布的 sha256 核对文件，再弹出平常的安装面板。以后用同样的方式添加新版本，会替换已经装好的那个。为了让这个按钮出现，打开 addons.mozilla.org 时会以 Firefox 的身份请求页面，不管你给它选了什么用户代理。其他网站的 .xpi 还是当普通文件下载。感谢 [Lakeland97](https://github.com/Lakeland97)。([#414](https://github.com/ZigaoWang/zigzag/issues/414))
- 你允许的网站可以访问这台 Mac 上监听端口的程序，比如编辑器、下载助手或配套 App 运行的本地代理。Chrome 和 Firefox 允许安全页面访问 `http://localhost` 和 `ws://localhost`，WebKit 却把它当作混合内容拒绝，所以改由 Zigzag 以网站自己的身份发出请求，再把结果交给它。默认关闭：先在“设置 › 隐私 › 允许网站访问这台 Mac 上的 App”里开启，再在网站设置里打开该网站的“这台 Mac 上的 App”。网页无法自己申请这两项。扩展访问这台 Mac 上的程序和以前一样。开启这项设置后，“设置 › 扩展”里每个扩展还会多一个“这台 Mac 上的 App”开关，默认关闭，打开后即使扩展没有这个地址的访问权限，它的 `http://localhost` 请求也能通过。只限本机回环：不包括本地网络，不包括其他机器，不包括浏览器屏蔽的端口（比如邮件用的 25），也不包括图片、脚本和样式表。([#321](https://github.com/ZigaoWang/zigzag/issues/321))
- 在三四个页面的分屏浏览里，拖动页面之间分隔线交汇的地方，可以同时调整两个方向的大小，指针在那里会变成斜向的调整箭头。在四个页面的网格里，按住 ⇧ 拖动左右页面之间的分隔线，只会移动指针这一侧的那一段，这样上面两个页面的宽度可以和下面的不一样。分开之后每一段都能单独拖动，在中间附近松开会吸附到中间，页面顶栏里的“重置平铺布局”会让网格重新均分。不按 ⇧ 拖动仍然和以前一样移动整条线，连按两下分隔线仍会让它回到中间。感谢 [Lakeland97](https://github.com/Lakeland97)。([#316](https://github.com/ZigaoWang/zigzag/issues/316), [#309](https://github.com/ZigaoWang/zigzag/issues/309))
- 扩展的地址栏关键词可以用了，比如 Raindrop.io 的“rd”。在命令栏里输入关键词，再按空格或 Tab：输入框前面会显示扩展的名称，接下来输入的内容会交给这个扩展，它给出的建议显示在下面。按 Return 交给扩展处理，⌘Return 在后台的新标签页中打开，⌘⇧Return 或 ⌥Return 在前台的新标签页中打开。按 Esc，或者什么都没输入时按删除键，就会退出关键词。两个扩展用了同一个关键词时，先安装的那个优先；Zigzag 已经用来搜索网站的关键词，比如 YouTube 的“yt”，仍然归那个网站。在无痕浏览窗口中，只有允许在那里使用的扩展的关键词有效。“设置 › 扩展”里不会再提示关键词无法使用。感谢 [git-bhanu](https://github.com/git-bhanu)。([#324](https://github.com/ZigaoWang/zigzag/issues/324))

### 修复
- 固定一个分组时，整个分组会保持完整：固定成一个以分组名称命名的文件夹，里面的标签页按原顺序放好，而不是每个标签页各自固定。取消固定其中任何一个页面，整个分组都会回来。([#325](https://github.com/ZigaoWang/zigzag/issues/325))
- 在 YouTube 上按住 ⌘ 点视频，现在总会在新标签页打开。以前有时会在当前标签页打开，因为 YouTube 自己的脚本把链接接了过去。现在按住 ⌘ 点链接，不管网页怎么处理点按，都会在新标签页打开。感谢 [Lakeland97](https://github.com/Lakeland97)。([#317](https://github.com/ZigaoWang/zigzag/issues/317))
- 每个 PDF 都在自己单独的辅助进程里打开，这本来是 0.9.2 要做到的：发布的版本里所有 PDF 共用一个，同时打开的 PDF 没能彼此隔开。
- 扩展的右键菜单能正常显示表情和符号了，比如 📋 和 ⌘，不会再变成“ðŸ“‹”这样的乱码。用后台脚本的扩展（大多数 Firefox 附加组件都是这样）之前文字的编码读错了。感谢 [mrfragger](https://github.com/mrfragger)。([#277](https://github.com/ZigaoWang/zigzag/issues/277))
- 只在你点按它的那个标签页打开侧边栏的扩展，比如 ChatGPT 的扩展，现在点它的按钮就会打开侧边栏，不会再点了没反应。
- 来自其他 App 的链接现在默认在 Zigzag Mini 中打开，就像 Arc 的 Little Arc。按 ⌘O 可以把网页移到标签页里，不想要的话可以在“设置 › Zigzag Mini”中关闭。第一次打开时会有一条小提示说明这些，也可以直接点“改用标签页”。([#246](https://github.com/ZigaoWang/zigzag/issues/246))
- 网站设置有了自己的宽度，不再跟着边栏走，边栏很窄时里面的文字不会再被截断或换行。从边栏打开时，边栏太窄它会延伸到网页上；地址栏在网页上方时，它在地址下方以平常的宽度打开。感谢 [Tuszy42](https://github.com/Tuszy42)。([#335](https://github.com/ZigaoWang/zigzag/issues/335))
- 需要较新 Chrome 的扩展（比如 Heylogin）可以从 Chrome 应用商店安装了，不再显示已下架：Zigzag 之前告诉商店自己是 Chrome 140。感谢 [datarip](https://github.com/datarip)。([#336](https://github.com/ZigaoWang/zigzag/issues/336))
- 从文件导入现在支持各个浏览器导出的 bookmarks.html，Firefox、LibreWolf、Safari、Chrome 和 Edge 都可以。网页会连同文件夹一起放进单独的空间，和从这台 Mac 上的浏览器导入一样。感谢 [mrfragger](https://github.com/mrfragger)。([#330](https://github.com/ZigaoWang/zigzag/issues/330))
- 迷你播放器回到标签页的箭头不会再没反应了：它会在标签页现在所在的窗口里找到它，并把那个窗口带到前面；标签页已经在屏幕上时卡片会收起；标签页已经关掉时卡片会直接关闭。感谢 [Lakeland97](https://github.com/Lakeland97)。([#333](https://github.com/ZigaoWang/zigzag/issues/333))
- 扩展的弹出窗口打开时就会获得焦点，和 Chrome 一样，所以按钮的提示文字和悬停效果马上就会显示。以前要先在弹出窗口里点一下才会出现。弹出窗口关闭后，焦点回到你之前所在的网页或输入框。感谢 [mrfragger](https://github.com/mrfragger)。([#277](https://github.com/ZigaoWang/zigzag/issues/277))
- 页内查找现在能标出每一个匹配，包括直接写在按钮里、按弹性盒子排版的行里或紧挨着块元素的文字，比如 GitHub 议题列表里的作者名。WebKit 不在这些地方画高亮，所以匹配只闪一下就没了；现在这些匹配会单独标出来。网页重新绘制的匹配会在一秒内重新标出。感谢 [Lakeland97](https://github.com/Lakeland97)。([#329](https://github.com/ZigaoWang/zigzag/issues/329))
- Proton Pass 的弹出窗口现在以完整大小打开，能看到项目列表，不会再在搜索栏下面被截断。以前在弹出窗口里，Proton 问自己是不是开在标签页里时，Zigzag 回答的是你当前的标签页，于是它按一个并不存在的标签页去调整了大小。感谢 [JonasNowak](https://github.com/JonasNowak)。([#287](https://github.com/ZigaoWang/zigzag/issues/287))
- Proton Pass 现在会在登录输入框里显示它的图标，点输入框时会列出你的登录信息。以前它在网页上的脚本还没找到输入框就停下了，因为它用到的一个浏览器函数（requestIdleCallback）WebKit 没有，现在 Zigzag 像 Chrome 一样给扩展提供这个函数。感谢 [JonasNowak](https://github.com/JonasNowak)。([#287](https://github.com/ZigaoWang/zigzag/issues/287))
- 扩展的弹出窗口里，图标会像在 Chrome 里那样排列。以前 Zigzag 会把每个没有自己宽度的图标撑满整行，紧挨着标题的图标就把标题挤成了一行一个字，比如 Dashlane 的菜单。现在图标保持网页给它的尺寸。([#340](https://github.com/ZigaoWang/zigzag/issues/340))
- 鼠标侧键的后退和前进在 Zigzag Mini 和已安装的网页 App 里也能用了，不再只在浏览器窗口里有效。感谢 [Tuszy42](https://github.com/Tuszy42)。([#345](https://github.com/ZigaoWang/zigzag/issues/345))
- 密码管理器扩展的通行密钥在网页打开期间会一直有效。以前 WebKit 可能丢掉网页的通行密钥对象，再换一个没有扩展挂钩的新对象，登录就交给了浏览器，而不是 Bitwarden 这类扩展。Zigzag 现在也会给 Strongbox 让路，和 1Password、Bitwarden 一样。感谢 [bkonia](https://github.com/bkonia)。([#344](https://github.com/ZigaoWang/zigzag/issues/344))
- 在空间之间轻扫时，窗口颜色会跟着手指从一个空间的颜色渐变到下一个，取消轻扫时会变回原来的颜色。以前要等手指松开，颜色才会变。
- 登录页面在用户名栏提供通行密钥后（例如 GitHub），通行密钥仍然可以正常使用。以前重新载入这样的页面，或者再次请求通行密钥时，请求可能被拒绝，之后所有网站的通行密钥都会直接失败，没有任何提示，直到重新启动 Mac。如果你的通行密钥现在已经失效，更新后请重新启动一次 Mac。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#348](https://github.com/ZigaoWang/zigzag/issues/348))
- 在扩展弹窗里改的设置不会再自己变回去了。Strongbox 的“填充”开关每次点完显示的都是点之前的状态，重新打开又反过来，因为 WebKit 有时会在扩展上一次保存还没完成时就先读了存储。现在每个扩展的保存和读取都按它调用的顺序完成，和 Chrome 一样。感谢 [bkonia](https://github.com/bkonia)。([#350](https://github.com/ZigaoWang/zigzag/issues/350))
- 按住分组的名字把整个标签页分组拖到固定标签页那里，现在会把整组固定成一个文件夹，和“固定分组”、⌘D 一样。之前分组那一行根本放不进去，松手后又回到标签页里。单独拖分组里的一个标签页，还是只固定那一个。感谢 [Lakeland97](https://github.com/Lakeland97)。([#325](https://github.com/ZigaoWang/zigzag/issues/325))
- 按住 ⇧ 点链接仍然交给网页处理，所以在一排本身是链接的行上按住 ⇧ 选取一段，和以前一样好用；但网页如果随后把当前标签页送到这个链接，比如 GitHub 的文件列表，它会在“速览”卡片中打开，不再移动当前标签页。按住 ⌥ 也一样：网页原本会跳转的链接改为下载。感谢 [Lakeland97](https://github.com/Lakeland97)。([#322](https://github.com/ZigaoWang/zigzag/issues/322))
- Zigzag 启动后第一次按 ⌘, 会马上打开设置，不再要等好几秒。以前打开设置时会把每个部分要列的内容都读一遍，比如网站数据、扩展和已安装的 App；现在只在你第一次打开某个部分或搜索时才读取。感谢 [Lakeland97](https://github.com/Lakeland97)。([#357](https://github.com/ZigaoWang/zigzag/issues/357))
- 固定标签页收起时，打开着的固定页面会显示在所在文件夹的名字下面，和展开时一样缩进，而不是一个个单独列出。以前收起时固定一个分组，看起来像散成了几个单独的固定标签页；现在会显示成它那一个文件夹。没有打开页面的文件夹仍然隐藏。感谢 [Lakeland97](https://github.com/Lakeland97)。([#325](https://github.com/ZigaoWang/zigzag/issues/325))
- 像 YouMind 这样在后台检查登录状态的扩展，在它的网站上登录后就能认出你已登录，和在 Chrome 里一样。扩展向自己的网站查询账户时如果没写明要带上 Cookie，WebKit 会漏掉网站的 SameSite Cookie，而大多数登录用的正是这种 Cookie，所以扩展一直停在登录页面。
- 安装为 App 的 YouTube Music，窗口被其他窗口挡住或在另一个桌面上时，也会接着播下一首了。以前被挡住的窗口里的网页会被当成隐藏，下一首开始不了，所以每首歌放完就停住。现在正在播放声音、又没有在放视频画面的网页，在窗口被挡住时仍算作显示在屏幕上，安静 30 秒后才不再这样，浏览器窗口里也一样；被挡住的窗口里正在播放的视频仍会被当成隐藏，不会一直绘制画面。感谢 [Lakeland97](https://github.com/Lakeland97)。([#199](https://github.com/ZigaoWang/zigzag/issues/199))
- 隐藏边栏时，在后台新标签页中打开的链接不再显示提示，而是直接显示新标签页在边栏里的那一行。它会从边栏那一侧滑出来，出现在这个标签页在列表里的位置，停一会儿再滑回去。每个链接都有自己的一行，连着打开好几个也一样；网页加载时，这一行会跟着显示网页的标题和加载动画，不再只显示网站的名字。点按某一行就切到那个标签页，鼠标停在上面它们就不会收回去。感谢 [Lakeland97](https://github.com/Lakeland97)。([#272](https://github.com/ZigaoWang/zigzag/issues/272))
- 已固定的标签页或收藏的网页载入后，外框淡了很多，只是轻轻提示，不再像一个框，深色模式下尤其明显。感谢 [drewbeck](https://github.com/drewbeck)。([#351](https://github.com/ZigaoWang/zigzag/issues/351))
- 标签页的声音按钮现在紧跟在标题后面，和最后一个字隔一个空格，大小和文字一样并落在文字的行上，不再放在行尾 × 的位置。静音和播放时喇叭的位置一样。只在网页播放声音或已静音时显示，点按可以静音或取消静音。收藏则在图标角上显示一个小标记。
- 导入的文件夹一开始都是折叠的，有上百个文件夹的书签文件不会再要滚很久。你原来就有的文件夹保持不变。感谢 [mrfragger](https://github.com/mrfragger)。([#343](https://github.com/ZigaoWang/zigzag/issues/343))
- “全部在标签页中打开”会把文件夹里的页面作为新标签页打开，放在新标签页该去的位置，而且都会马上开始加载，切过去时就已经好了。以前它是在原处打开固定标签页，看起来像什么都没发生。固定标签页保持不变，⌘Z 仍然会关掉这些新标签页。感谢 [mrfragger](https://github.com/mrfragger)。([#343](https://github.com/ZigaoWang/zigzag/issues/343))
- 在设置为总是显示滚动条的 Mac 上，速览里的滚动条重新变细，不再沿着卡片边缘出现一条宽宽的灰色滚动条。自己设置了滚动条样式的网页保持原样；滚动条只在滚动时显示的 Mac 上，以及在标签页里，网页仍用系统自己的滚动条，和 Safari 一样。
- 速览打开时，下面的页面不会再对鼠标指针有反应。以前在速览卡片上移动指针，会让下面页面的链接被悬停、视频预览开始播放，底部显示的链接也可能是下面页面的；现在只有速览里的页面能感知到指针，和在标签页里一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#374](https://github.com/ZigaoWang/zigzag/issues/374))
- 用双指捏合放大网页后，或网页比窗口稍宽时，左右轻扫会先滚动网页，不再直接后退或前进。和 Safari 一样，只有轻扫开始时网页已经在边缘，才会后退或前进。后退和前进现在也要扫得更远，或者快速一扫；箭头外圈会随着轻扫逐渐填满，松手就会跳转时完全填满，松手前停下或扫回去就会取消。感谢 [frarees](https://github.com/frarees)。([#377](https://github.com/ZigaoWang/zigzag/issues/377))
- 弹出窗口里网页自己的“打印”按钮能用了，比如 Apple Store 发票上的那个；在弹出窗口、Zigzag Mini 和已安装的 App 里按 ⌘P 也能打印了。以前弹出窗口不响应网页的打印请求，“文件 › 打印”在这些窗口里也找不到要打印的页面，只会发出提示音。
- 密码菜单里的“密码…”每次都能打开 Mac 的密码列表，点别处或按 Esc 就会关上。以前它可能刚打开就关掉，之后再也打不开，或者一直停在网页上，关了又冒出来。感谢 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 停在“设置 › 开发者”的标签页切换走时，Zigzag 不会再卡住一两秒了。之前标签页的预览会把每个功能标志的开关和阴影都画一遍，连滚到看不见的也一样，而且每一行都会把自己的开关量好几次。感谢 [hungraw](https://github.com/hungraw)。([#379](https://github.com/ZigaoWang/zigzag/issues/379))
- Zigzag Mini 顶栏的按钮之间留出了间距，悬停时的底色不会再连成一片；在那里编辑网址时，输入框也只占空间名称和按钮之间的位置，不会再盖住它们。窗口很窄时，输入期间按钮会先让开。弹出窗口和已安装的 App 里的按钮也一样留出了间距。
- “网站设置”里的“保留 Cookie”只在“设置 › 隐私”里打开“退出 Zigzag 时清除 Cookie”时才显示。没打开时，除非你按“清除 Cookie…”，否则什么都不会清除，这个开关看起来像没用；这种情况下用设置里的“为这些网站保留 Cookie”列表就行。“网站设置”开着的时候切换这个设置，它会马上跟着变。感谢 [Lakeland97](https://github.com/Lakeland97)。([#383](https://github.com/ZigaoWang/zigzag/issues/383))
- 打开深色网页后，被 Zigzag 画成深色的网页（比如 Shopify 的结账页）上方的栏也是深色的，不会再变成白色。以前网页有一部分样式没能变暗时，下面那层白色背景决定了栏的颜色，虽然网页本身看起来是深色的。感谢 [Lakeland97](https://github.com/Lakeland97)。([#250](https://github.com/ZigaoWang/zigzag/issues/250))
- 在白色或很浅的空间里，鼠标移到边栏的按钮和行上或按下时也能看出来了。以前的高亮是一层白色，在白色上看不见；现在白天是空间颜色稍深一点的样子，在每种空间颜色上都差不多清楚，晚上也更清楚一点。
- 点边栏底部的空间图标时，图标不会再往下移了。鼠标移上去和按下时的样子和旁边的按钮一样，按下时也是从中间稍微缩一点。
- 发送到服务的下载规则，现在先写地址，方法放在后面的括号里，比如“以 .torrent 结尾的文件交给 127.0.0.1（load.start）”，不再是“load.start · 127.0.0.1”。网页上方的提示也这样写，规则下面网站保留的选择显示为“youtube.com：转交”。感谢 [Lakeland97](https://github.com/Lakeland97)。([#367](https://github.com/ZigaoWang/zigzag/issues/367))
- “网站设置”和“设置 › 隐私 › 网站”里的全屏开关改名为“全屏时留在窗口内”，不再叫“全屏幕只填满网页”；“网站设置”里开关下面会写明现在在这个网站上会怎样：“视频只铺满网页，不占满屏幕”或“视频铺满整个屏幕”。感谢 [Lakeland97](https://github.com/Lakeland97)。([#385](https://github.com/ZigaoWang/zigzag/issues/385))
- 密码扩展可以从自己的弹出窗口填写网站自身的登录框（HTTP 基本认证）了。以前 Zigzag 的登录框出现后，再在扩展里选登录信息不会有任何反应；现在登录框还开着时，第一个由扩展给出的用户名和密码会直接登录并关掉登录框。感谢 [Tuszy42](https://github.com/Tuszy42)。([#387](https://github.com/ZigaoWang/zigzag/issues/387))
- 扩展在速览里的网页上和在标签页里一样好用了。以前速览里的网页对扩展来说不算标签页，像 SponsorBlock 这样的扩展能在网页上运行，却收不到后台的回复，也不知道自己在哪个标签页里。现在它是所在窗口的一个标签页，速览打开时就是当前标签页，打开、变化和关闭时扩展都会知道；“作为标签页打开”后仍是同一个标签页。在无痕浏览窗口中，只有你允许的扩展能看到它。感谢 [Lakeland97](https://github.com/Lakeland97)。([#374](https://github.com/ZigaoWang/zigzag/issues/374))
- 同一个网站在每个标签页、固定标签页、收藏和 Zigzag Mini 里显示的图标都一样了。以前两个 GitHub 标签页可能一个显示章鱼猫，另一个显示 GitHub 的圆角主屏幕图标，取决于哪个先加载。现在网站自己的图标总是优先于主屏幕图标，主屏幕图标只在网站没有自己的图标时才用；网页换了图标（比如 GitHub 在深色模式下会换），标签页上的图标也会跟着换。([#386](https://github.com/ZigaoWang/zigzag/issues/386))
- 在边栏里选中几个标签页后按住 Delete 键，只会关闭它们一次，剩下的按键不会再传到网页里，以免删掉文本框里的文字。边栏里的 Delete 键只对用 ⌘ 或 ⇧ 点按选中的行起作用；普通点按一个标签页后，按键仍然交给网页，要关闭它请按 ⌘W。感谢 [Lakeland97](https://github.com/Lakeland97)。([#375](https://github.com/ZigaoWang/zigzag/issues/375))
- 你在警告页上为本地服务器信任的证书，会记在“设置 › 开发者”里。列表旁边的“添加网站…”会打开一个本地 HTTPS 服务器，让你在警告页上信任它。每个端口单独记住，所以一台 NAS 上的多个 HTTPS 服务各有一份信任记录。通过网络地址访问的 NAS 或容器不用每次启动都再问一遍。网页仍然显示为不安全。点服务器旁边的“移除”会重新显示警告。公开网站的证书信任仍然只在本次启动中有效。感谢 [datarip](https://github.com/datarip)。([#400](https://github.com/ZigaoWang/zigzag/issues/400))
- 网站访问权限设为“在你点按它时”或“在特定网站上”的扩展，不会再在其他网站上运行。以前扩展运行时改了它的网站访问权限，它的内容脚本仍会在所有网站上运行，直到 Zigzag 重新启动。现在“在你点按它时”只把你点按它的那个标签页交给扩展，直到这个标签页去了别的网站或被关掉，和 Chrome 一样，不再记住你点按过它的每个网站。从扩展的网站访问权限里去掉网站时，扩展会重新启动；为某个网站关闭扩展不会让扩展重新启动。它的后台只能和这台 Mac 以及它现在能访问的网站建立 WebSocket 连接。
- “设置 › 开发者”里的列表从“添加”按钮到第一行选项的间距现在保持一致。“开发者模式中的网站”以前比“页面大小”更近。感谢 [datarip](https://github.com/datarip)。([#396](https://github.com/ZigaoWang/zigzag/issues/396))
- 同一地址上的多个服务各自保留自己的图标。同一台服务器上不同端口的两个应用会在各自的标签页显示自己的图标。以前最后打开的那个会把图标用到这个地址的所有标签页上。感谢 [datarip](https://github.com/datarip)。([#398](https://github.com/ZigaoWang/zigzag/issues/398))
- 在设置里搜索时不再卡顿，切换到“设置 › 快捷键”时也更快了。之前每次都会重新生成所有快捷键的行。感谢 [hungraw](https://github.com/hungraw)。([#402](https://github.com/ZigaoWang/zigzag/issues/402))
- 像 SingleFile 这样的扩展，可以把它在自己的隐藏页面里生成的网页保存下来了。扩展用 blob 地址生成的文件，以前是从 Zigzag 自己的页面开始下载的，WebKit 不允许那个页面读取它，下载就中断了，扩展会把它当成错误提示出来。现在下载从扩展自己的页面开始，能照常保存。感谢 [datarip](https://github.com/datarip)。([#407](https://github.com/ZigaoWang/zigzag/issues/407))
- 网站在页面上弹出的询问，比如带“好”和“取消”的“github.com 提示”、登录框或选择证书，现在会跟着下面的网页变成浅色或深色，和摄像头、位置的请求卡片一样。以前在浅色的空间里，深色网站弹出的询问还是白色的；询问显示时网页变了，它也会跟着变。感谢 [Lakeland97](https://github.com/Lakeland97)。([#300](https://github.com/ZigaoWang/zigzag/issues/300))
- Passbolt 能正常启动了，点按它的工具栏按钮也有反应了。有些扩展的后台放在一个文件夹里，并按名称载入同一文件夹里的其他脚本，Passbolt 就是这样。在 Zigzag 里它们找不到这些脚本，后台一直没能启动，点按按钮也就没反应。现在它们会从后台自己的文件夹载入，和在 Chrome 里一样。感谢 [bkonia](https://github.com/bkonia)。([#393](https://github.com/ZigaoWang/zigzag/issues/393))
- 全屏不太会再卡在一半了（窗口能被拖动、也看不到窗口按钮）。macOS 还在把窗口切进或切出全屏时，Zigzag 不再去挪窗口按钮；如果 macOS 没能进入全屏，窗口会恢复平常的标题栏和按钮。感谢 [Lakeland97](https://github.com/Lakeland97)。([#401](https://github.com/ZigaoWang/zigzag/issues/401))
- 在扩展的右键菜单里固定扩展；点按扩展的图标总是会打开它。以前“网站设置”里每个扩展图标的角上有个小小的固定按钮，想打开扩展时常常点成了固定。现在“固定到地址栏”放在菜单最前面，已固定的扩展会显示一个小图钉标记，点在标记上也是打开扩展。
- 边栏里分屏那一行的 × 现在只关闭它所在的那一页，和 Arc 一样，不再把整个分屏都关掉。× 出现在你指着的那一部分上，没指着时在你正在用的那一页上；那个标签页关闭后，另一个会作为单独的标签页留在原来分屏那一行的位置。用鼠标中键点按也只关闭指针下的那一页。要全部关闭，可以在这一行的右键菜单里选“关闭整个分屏浏览”；按 ⌘Z 会把关掉的页面放回分屏里。([#404](https://github.com/ZigaoWang/zigzag/issues/404))
- ⌥⌘↓ 和 ⌥⌘↑，以及 ⇧⌘] 和 ⇧⌘[，会去边栏里你看到的下一行或上一行，到头了就绕回另一端，和 Chrome、Arc 一样。以前它们按固定标签页保存的顺序走，而不是显示的顺序，还会走进合上的文件夹里的页面和折叠起来的分组里的标签页，分屏的两个页面要各走一次，没打开的固定标签页则被跳过。现在一个分屏只算一站，回到它时显示你上次在用的那一页。([#403](https://github.com/ZigaoWang/zigzag/issues/403))
- “显示 › 开发者”里多了“在页面上方显示工具”和“隐藏页面上方的工具”，和“设置 › 开发者 › 在页面上方显示工具”是同一个开关，控制开发者模式下页面上方那条工具栏：拷贝链接、控制台、检查元素、页面外观和尺寸、重新载入和 ⋯。在设置里搜索“工具栏”也能找到它。这条工具栏只在开发者模式的页面单独显示时出现；分屏浏览时，每个页面的工具在它的“网站设置”里。([#405](https://github.com/ZigaoWang/zigzag/issues/405))
- 查找栏关着的时候按 ⌘G 或 ⇧⌘G，会重新打开查找栏，跳到下一个或上一个匹配项。以前按 ⌘G 会跳过一个。
- 网页里嵌的框架中的链接，按住 ⌘ 点按或用中键点按，现在也会在新标签页打开：默认在后台，按住 ⇧ 就在前台，和网页其他地方一样。以前会直接在框架里打开。普通点按还是在框架里打开。
- 在磨砂玻璃的空间里，120 Hz 屏幕上的滚动和动画流畅了。以前这种空间的窗口是透明的，而 macOS 每秒只把透明窗口上屏 80 次，所以滚动一顿一顿的；现在只有透明玻璃需要透明窗口，磨砂空间看起来不变，并按屏幕的完整刷新率上屏。感谢 [FammasMaz](https://github.com/FammasMaz)。([#394](https://github.com/ZigaoWang/zigzag/issues/394))
- 网站请求显示通知，或者使用你的摄像头、麦克风、位置时，“记住对此网站的选择”默认是勾上的，所以选“允许”或“不允许”都会对这个网站一直有效，和 Chrome 一样。以前默认不勾，答案只管到网页重新载入为止：Gmail 和 Slack 的通知重新载入后就没了，视频通话网站每次打开都要再问一次摄像头。取消勾选就只对这个网页有效。已经保存的选择保持不变，无痕浏览窗口也照样什么都不记。([#410](https://github.com/ZigaoWang/zigzag/issues/410))
- ⇧⌘R 现在是重新载入并忽略缓存，和 Chrome、Arc 一样，“显示阅读器”改成了 ⌥⌘R；以前和 Safari 一样，两个是反过来的。安装为 App 的网站里，“重新载入并忽略缓存”也改成了 ⇧⌘R。你在“设置 › 快捷键”里改过的快捷键保持不变；如果你已经把 ⇧⌘R 或 ⌥⌘R 给了别的操作，它们还是归那个操作。([#413](https://github.com/ZigaoWang/zigzag/issues/413))
- 关闭当前标签页后，会转到它下面的标签页，在最后一个时转到上面的，和 Chrome 一样。如果这个标签页是从另一个页面打开的，而你之后还没切换过标签页，就转到那个页面打开的下一个标签页，没有的话就回到那个页面。以前不管多久之前打开的，都会回到打开它的页面，否则回到你之前看的那个标签页，所以用 ⌘W 一个个看完搜索结果时总是回到搜索页，关掉在后台打开的链接时可能会跳到最后打开的那个链接。把当前标签页移到另一个空间、另一个窗口或 Zigzag Mini 时，也按同样的方式转过去。固定标签页和收藏关闭时和以前一样。([#412](https://github.com/ZigaoWang/zigzag/issues/412))
- ⇧⌘T 会重新打开你在 Zigzag 里最后关闭的东西，不管是一个标签页还是整个窗口，和 Chrome 一样。标签页会回到它原来的窗口，那个窗口已经关了的话就回到你当前的窗口；只有在没有可以重新打开的东西时，它才会变灰。以前它只会重新打开当前窗口里关掉的标签页，所以只要还开着别的窗口，就打不开关掉的窗口，在没有关过标签页的窗口里也是灰的。“历史记录 › 重新打开已关闭的窗口”仍然保留。无痕浏览窗口只会重新打开它自己的标签页，无痕浏览窗口里的东西也绝不会在别的窗口里重新打开。([#411](https://github.com/ZigaoWang/zigzag/issues/411))
- 页面贴着窗口边缘时，分屏浏览里的页面靠得更近了：间距从 8 点缩小到 4 点，扩展的侧边面板也一样近。分隔线还是和以前一样好拖。页面带边框时，间距仍然和页面四周的边距一样。
- 指向或按下图标按钮时的高亮，在任何颜色的空间里都看得清了，包括黑色和其他很深的颜色，以前在这些空间里几乎看不出来。边栏的按钮、空间按钮、分屏页面顶栏、预览、Zigzag Mini、弹出窗口、安装为 App 的网站，还有各个面板和设置里的图标按钮，都用同一条规则：一层白色或黑色，深浅刚好能从下面的颜色里显出来，按下时再深一点。
- 细长的圆角输入框两端又是圆的了，比如在 Zigzag Mini 顶栏里编辑的地址。以前它的圆角比高度的一半还大，所以两端是尖的。
- 边栏里分屏那一行的 × 现在显示在它要关闭的那一页里面。指针移到某一页上，那一部分会亮起来，并出现它自己的 ×，提示写着“关闭”和那一页的标题；在你正在用的那一行，× 显示在你正在用的那一页上。以前它单独显示在这一行的末尾，看起来像是会关掉整个分屏。某一部分太窄、放不下图标和 × 时，指针移上去 × 会显示在图标的位置。
- 点分屏浏览里某一页顶栏上的地址，现在会在地址原来的位置、按原来的大小编辑，颜色跟着这一页的深浅，和 Zigzag Mini 的顶栏一样。以前不管页面是什么颜色，都会弹出一个更高的白色框，盖住顶栏上的按钮。
- 点弹出窗口的地址时，地址会显示在和 Zigzag Mini、分屏顶栏一样的地址框里并被选中，字体和选中颜色也一样，不再是一行普通文字。
- 轻扫后退或前进时，箭头填满那一下触控板只震一次，不管扫得多快。以前用中等速度轻扫，箭头会在快要松手就跳转的位置反复填满又变空，每次都震一下。现在填满后会一直保持，直到往回扫一点，或者快速一扫后停在半路，松手的结果和箭头显示的一致。感谢 [frarees](https://github.com/frarees)。([#377](https://github.com/ZigaoWang/zigzag/issues/377))
- OldTwitter 在 x.com 上又能用了。它给请求签名时要用到一个沙箱页面，而 WebKit 里 X 的安全策略会挡住它；现在 Zigzag 会把扩展自己的沙箱脚本放在一个独立的内容环境里运行，这个环境拿不到扩展 API，网站自己的安全策略保持不变。感谢 [datarip](https://github.com/datarip)。([#417](https://github.com/ZigaoWang/zigzag/issues/417))
- 密码菜单里的“密码…”第一次点按就有效，会直接在栏位旁打开 Mac 的密码列表，不再先闪出一个 macOS 自己的“密码”小菜单。连按两下也不会再把光标放进下一个栏位，或者把列表打开在屏幕角落。滚动网页、前进或后退、切换标签页、移动窗口或调整窗口大小时，列表会关上，和 Safari 一样。现在菜单一出现，“密码…”就能点；填写登录信息的那几行仍然要等半秒，免得网页让你在点别处时选中它。感谢 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 在四个页面的分屏浏览里，按住 ⇧ 拖动上下页面之间的分隔线，只会移动指针这一侧的那一段，这样一个页面可以比旁边的页面更高或更矮，和 ⇧ 拖动左右之间的分隔线一样。一次只能分开一条线：另一条已经分开时，按住 ⇧ 也会移动整条线。分开的一段会吸附到中间或另一段，看哪个更近，参考线会显示它会停在哪里。感谢 [Lakeland97](https://github.com/Lakeland97)。([#426](https://github.com/ZigaoWang/zigzag/issues/426))
- 链接的右键菜单现在和 Chrome 一样，第一项是“在新标签页中打开链接”，然后是新窗口、无痕浏览窗口和速览。“打开链接”会在当前标签页打开，和直接点按一样，现在放到它们下面，不再排在第一。感谢 [retorquere](https://github.com/retorquere)。([#419](https://github.com/ZigaoWang/zigzag/issues/419))
- 边栏底部的空间图标对齐了。每个图标都在按键正中，大小一致，火焰、书本和星星看起来是整齐的一排，表情符号也不再比符号偏高或偏低。
- 收藏的图标在任何边栏宽度下都保持正方形并居中，不会再大出一点、偏开半个点。
- 网站设置里扩展网格的图标都对齐到整点，第一行下面的图标也和第一行一样清晰。
- “设置 › 隐私 › 网站权限”又会在标题下面直接列出网站了。beta 6 里这个列表被画到了整整一个列表高度之下、第二个“网站权限”标题下面，看起来像是空的，“允许网站访问这台 Mac 上的 App”开关也不见了。现在在网站设置里改的选项，设置开着时也会马上显示出来，不管在哪个窗口。感谢 [Lakeland97](https://github.com/Lakeland97)。([#420](https://github.com/ZigaoWang/zigzag/issues/420))
- 分屏那一行里，如果某个页面的位置放不下标题和扬声器，扬声器会变成页面图标角上的小标记，和收藏里的一样，这样标题能留住，扬声器也和图标对齐。点按它仍然可以静音或取消静音。只显示图标的部分，鼠标指向时会在角上显示收藏那样的小 ×，不再用 × 替换图标，图标和扬声器都会留着。
- 在 macOS 26 及更早版本上，从 Mac 的“密码”列表里选一个登录信息，用户名也会一起填好，不再只填密码。感谢 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 在 macOS 26 及更早版本上，滚动页面、后退或前进、点按别处时，Mac 的“密码”列表会关闭；每次打开它，搜索栏都能输入，不再只有第一次可以。感谢 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 输入框下的密码菜单在你开始滚动时就会隐藏，鼠标停在菜单上也一样，不再等滚动结束才消失。点按菜单已经打开的那个输入框，菜单会保持打开，不再关掉又重新打开。感谢 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- “1Password 正在它的 App 中等你”的提示，现在只在你刚用过 1Password 之后出现：点了它的按钮、在它的弹出窗口里操作、用了它的快捷键，或者正在填登录栏。提示只出现在你操作的那个窗口。Mac 唤醒或扩展重启后 1Password 自己重新连接时，不会再在你做别的事时弹出来。
- “设置 › 扩展”和扩展菜单里的“获取扩展”除了 Chrome 网上应用店，现在也能打开 Firefox 附加组件；还没有扩展时，设置里也会提到这两个地方。在 addons.mozilla.org 的扩展页面上，安装按钮会和 Chrome 网上应用店的一样显示“添加到 Zigzag”，不再是“添加到 Firefox”。感谢 [Lakeland97](https://github.com/Lakeland97)。([#423](https://github.com/ZigaoWang/zigzag/issues/423), [#424](https://github.com/ZigaoWang/zigzag/issues/424))
- 在 addons.mozilla.org 上点“添加到 Firefox”，每次都会打开安装面板。Zigzag 现在在你点按的那一刻就检查这次点按和 Firefox 附加组件公布的文件，不再等文件开始下载时才检查；那时标签页的地址可能已经变了，.xpi 就会落到“下载”里。商店没有回应时会再问一次，还是没有回应就会提示原因，不会把文件存下来。感谢 [Lakeland97](https://github.com/Lakeland97)。([#429](https://github.com/ZigaoWang/zigzag/issues/429))
- 从 addons.mozilla.org 添加扩展时，只会在安装面板里问一次，和 Chrome 网上应用店一样，不再先问是否允许这个网站下载文件。这个网站或其他网站的其他下载仍然照旧询问，你为这个网站选的“阻止”也仍然有效。感谢 [Lakeland97](https://github.com/Lakeland97)。([#428](https://github.com/ZigaoWang/zigzag/issues/428))
- 下载面板的宽度够放下它自己的文字了。边栏很窄时，“打开下载文件夹”不会再被截成“…”，下载项下面的状态也能完整显示；需要时面板会稍微伸到页面上。很长的文件名仍然在中间省略。感谢 [Lakeland97](https://github.com/Lakeland97)。([#430](https://github.com/ZigaoWang/zigzag/issues/430))
- ⌥⌘← 和 ⌥⌘→ 现在总是切换空间，即使页面自己也用这两个键，和切换标签页、窗口的键一样。以前用到这两个键的页面会先拿到它们，空间不会切换。
- “关闭下方的标签页”出现在“设置 › 快捷键”里了，可以给它设一个快捷键。它本来就该在那里，但之前被漏掉了，所以一直没法设。
- 声音停了之后，标签页上的扬声器会消失。像 TikTok 嵌入的播放器这样，视频的声音经过网页自己的音频处理时，暂停后很久扬声器还一直亮着，其实什么都没在播放，边栏底部的卡片也一直是它，而不是真正在播放的标签页；这时标签页也没法休眠，好像还在播放一样。
- 浏览器放一阵子之后，1Password 在登录框里的菜单又能弹出来了，像 Apple 这样分步登录的网站，下一步也会填好密码。它的后台停下以后，网页再找它时有时不会重新启动，菜单和填写就一直等着，直到你点按 1Password 的按钮。现在网页的消息没有回应时，Zigzag 会把后台启动起来，所有扩展都一样。
- 在网页的搜索框或其他普通输入框里打字时，不会再弹出“1Password 正在它的 App 里等你”的提示。只有刚用过 1Password 本身时才会出现：点了它的按钮、用了它在网页里的菜单，或者在登录或密码输入框里。
- 快速一扫让后退或前进箭头填满后，手指停下时，外圈不会再从满圈跳回一半。现在外圈只跟着扫过的距离走，箭头变成实心才表示松手就会跳转，快速一扫后停在半路只会让实心消失。感谢 [frarees](https://github.com/frarees)。([#377](https://github.com/ZigaoWang/zigzag/issues/377))
- 无痕浏览窗口不再把页面加入收藏，也不再给固定标签页和它们的文件夹改名、归档或移动，你保存的页面保持原样。
- 按网站路径设置的空间规则现在也适用于这个网站的 www. 地址，和整个域名的规则一样：github.com/org1 也会匹配 www.github.com/org1，写了 www. 的规则也会匹配不带 www. 的地址。
- 空间编辑器会说明“透明”玻璃为什么显示成了“磨砂”：使用电池或在低电量模式下，“玻璃”下方会有一行说明，接上电源或关闭低电量模式后就会消失。
- 从窗口右侧的按钮打开的菜单（比如“设置 › 扩展”里的“获取扩展”）现在向内展开，和按钮右边缘对齐，不再超出按钮。
- 从工具栏按钮登录 Passbolt 能成功了，不会再转一会儿后提示“Authentication is required to continue”。Passbolt 用表单数据发送登录请求，Zigzag 把这类请求交给了 WebKit，而 WebKit 丢掉了 Passbolt 服务器返回的会话 Cookie，所以下一个请求被当成未登录。现在扩展向它有权访问的网站发送表单数据、文件等非文本内容时，也会带上并保存这个网站的 Cookie，和文本请求以及 Chrome 里一样。感谢 [bkonia](https://github.com/bkonia)。([#393](https://github.com/ZigaoWang/zigzag/issues/393))
- 会列出已打开标签页的扩展，现在能看到一个窗口里所有空间的标签页，和 Chrome 列出窗口里的所有标签页一样。以前它们只能看到当前空间的标签页；当前空间属于另一个个人资料时，则一个也看不到，所以要找自己的页面或当前标签页的扩展可能什么都找不到。无痕窗口里的标签页仍然只会列给允许在无痕窗口中运行的扩展，它的地址和标题也仍然只给有权读取的扩展。对窗口里所有标签页操作的扩展，比如关闭重复标签页或保存全部标签页的扩展，现在也会作用到这个窗口里其他空间的标签页，和 Chrome 里一样。
- 在 macOS 26 及更早版本上，从 Mac 的“密码”列表里选一个登录信息，用户名和密码都会填好。macOS 只会把用户名填进它和密码栏配成一对的栏位，而 Zigzag 盖在网页上的那个栏位从没被配上，所以只填了密码。感谢 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 当前标签页在“固定”和“标签页”之间移动后（比如点星标把它固定），会恢复它自己那层淡淡的阴影。以前移动时浮起来用的阴影会留下来，更大更深，还可能和这一行分开，飘在它下面。
- 空间编辑器色轮上渐变的两个圆点又都能拖了。两种很浅的颜色挨在中间时，按第二个点会抓成第一个；现在离鼠标近的那个点才会动。
- 在空间编辑器里点“自定”色块，色轮和“明暗”一定会出来。以前它们已经展开时再点一下会收起来，下面“效果”又开着，就看不出怎么再打开了。
- 空间编辑器会在你打开它的地方旁边出现。以前在侧边栏顶部空间名字的菜单里点“编辑空间…”，它却跑到底部空间图标那里；现在就出现在名字旁边。从空间图标或 + 打开还是从底部升起来，从菜单栏或命令栏打开就在空间名字旁边。色轮和“效果”都展开、编辑器很高的时候也不会超出窗口，窗口矮的时候色轮会稍微缩小一点。
- 侧边栏里的右键菜单（标签页、固定标签页、文件夹、收藏、分屏和空间）现在都是 Zigzag 自己的菜单，和 + 按钮、空白处右键的菜单一样，每一项都有图标，也会显示你设置的快捷键。“移到”这类列表会在旁边展开。
- 网站设置面板四边留白一样了，上下间距也整齐了。以前最后一行下面的空只有两边的一半左右；现在上下左右一样宽，各部分之间距离一样，“此网站”和“扩展”这两个小标题离下面的行也一样近。⋯ 按钮、箭头和折起来的扩展图标都和开关的右边对齐。
- 侧边栏菜单和网站控制里“更改图标”的笑脸图标在深色模式下也是线条样式，和旁边的图标一致。macOS 在深色模式下会把那个笑脸画成实心，看起来像一个灰色圆片。
- 在窗口靠下的位置点右键，菜单只会往上挪到刚好放得下，和 macOS 自己的菜单一样，不会整个翻到鼠标上方。最上面的几项始终在鼠标旁边，不管在哪里点，“分开分屏浏览”“重新载入网页”都只要动一下鼠标。
- 图标面板底部的“选择图片…”和“使用网站图标”现在和上面的搜索框对齐，下面留的边距也和左右一样。以前鼠标移上去时的底色会伸到面板边上，几乎碰到下面的圆角。
- 按住 ⌘ 或 ⌃ 时出现的数字，在你继续按住并按 ⌘1–⌘9 或 ⌃1–⌃9 时会一直留着，跟着你去的标签页或空间更新，方便接着按下一个。以前按第一个数字就消失了。按别的键、点一下或松开时仍会马上消失，快速按 ⌘1 也不会出现数字。
- 按钮里的图标现在按像素居中，不会再对齐到整点而偏半个点。
- 分屏时每个页面顶栏上的刷新按钮和前进、后退对齐了，不会再偏低一点。
- 分屏页面顶栏里的按钮和地址栏上下留白一样了，不会再偏上半个点。
- 分屏里用 http 打开的页面，顶栏地址栏也会显示“不安全”的标记了，和侧边栏一样。
- 分屏里打开的本地文件，顶栏地址栏显示文件名了，不再只显示“file:”；“历史记录”和“设置”页面也显示名字。
- 侧边栏里文件夹和标签组的名字现在用空间自己的文字颜色了，和下面的固定页面、标签页一样，不再是纯黑或纯白。
- 在侧边栏里重命名标签页、文件夹或标签组时，输入的名字保持行原来的文字颜色，不会突然变成纯黑或纯白。
- 分屏时，“已拷贝链接”这类提示会出现在页面顶栏下面，不再挡住顶栏上的按钮，和查找栏一样。
- 在侧边栏里开始重命名标签页、文件夹或标签组时，名字停在原来的位置，不会往下掉半个点。
- 侧边栏顶部的空间名字现在和下面的图标、“标签页”标题左边对齐。以前普通大小的名字偏右一个点，大字号的偏右半个点。
- 侧边栏里的“标签页”标题现在和图标左边对齐，不再偏右半个点。
- 命令栏里“搜索 Wikipedia”这类提示旁边的 Tab 键，现在和下面选中结果的回车键右边对齐了，不会再往里缩 2 个点。
- 速览打开本地文件时，顶栏会显示文件名了，和侧边栏一样，不再在图标旁边空着。
- 确认框和表单里的说明文字现在和标题左边对齐了，不会再往里缩 2 个点。
- “新功能”里的 App 图标现在和下面的标题、列表左边对齐了，不会再往里缩 5 个点。
- 带图标的提示（比如缩放比例）现在文字右边的留白和图标左边一样了，不会再右边多出 3 个点。
- 用阅读器看本地文件时，顶部和结尾的“在…上阅读原文”会显示文件名了，不再空着。
- 欢迎窗口里二选一的步骤，没选的那个答案会一直带着描边。以前按钮一重绘描边就没了，“显示广告”“以后”看起来像普通文字。
- 欢迎窗口的“跳过”和上面的进度圆点在同一条线上了，以前低了 3 个点。
- 欢迎窗口的“上一步”和上面卡片的左边对齐了，就像“继续”和右边对齐一样，以前往里缩了 3 个点。
- 欢迎窗口“固定常用网站”这一步，每个网站的图标和名字在方块里上下居中了，选中后的底色上下留白一样。以前离上边 4 个点、离下边 11 个点。
- 欢迎窗口的导入步骤里，鼠标移到浏览器那一行时的底色每一行都是圆角了，和列表的外框一样；“保持网站登录”也用同样的圆角。以前只有第一行的上边是圆的（被外框裁出来的），其他行都是直角。
- 设置左侧栏里“翻译”的图标和其他图标一样大了。以前它宽了一半，23 个点，其他的大约 16 个点。
- 导入窗口里，一个浏览器的数量那行字折成两行时（比如带扩展的 Chrome），这一行会跟着变高。以前第二行字会跑出这一行，压在选中底色的边上。

## [0.9.2] - 2026-11-18

网站可以始终在你选的空间中打开；“隐藏元素”和“编辑样式”可以藏起网站的一部分或改它的样子；归档有了自己的列表；下载规则能把链接和文件交给其他 App；窗口可以共享标签页；可以给单个网站关掉 JavaScript；“历史记录”菜单更像 Safari；高刷新率屏幕上滚动更流畅。

### 新功能
- 下载规则：在“设置 › 下载”里，可以按网址匹配，把下载或链接交给其他 App、脚本或 aria2、Motrix、yt-dlp 这样的下载工具。“添加规则”会先列出现成的规则，“App”一栏会列出你的应用，脚本也可以统一放在一个“Scripts”文件夹里。设置里每条规则都读起来像一句话，比如“以 .torrent 结尾的文件交给 aria2”，拖动就能调整顺序。规则第一次交出去时会先问你，可以选仅此一次、在此网站上始终，或这条规则始终如此，“设置 › 下载”会列出每条规则记住的选择。“打开网址”规则里的网页地址也可以直接在 Zigzag 里打开（当前标签页、新标签页或 Zigzag Mini），不再只能交给默认浏览器。交出去之前 Zigzag 会先问你，没有规则匹配的照常保存。详见 [docs/download-rules.md](https://github.com/ZigaoWang/zigzag/blob/main/docs/download-rules.md)。感谢 [Lakeland97](https://github.com/Lakeland97)。([#191](https://github.com/ZigaoWang/zigzag/issues/191))
- 在标签页下方的空白处双击会新建标签页，和 Arc 一样。边栏顶部仍然像标题栏一样，可以在“设置 › 外观 › 双击边栏新建标签页”里关掉。([#262](https://github.com/ZigaoWang/zigzag/issues/262))
- “全屏视频填满”设为“网页”时，填满网页的视频在指针移动时会在右上角显示一个按钮，点一下就进入真正的全屏。感谢 [Lakeland97](https://github.com/Lakeland97)。([#257](https://github.com/ZigaoWang/zigzag/issues/257))
- 把标签页拖到边栏里分屏那一行上，就能加成第三、第四个页面，就像把一个标签页拖到另一个上面会分屏一样。它会占你放下那一侧的四分之一，四个就是田字格。⌘Z 可以撤销。
- 边栏底部现在会给每个在后台放声音的标签页都显示一张“正在播放”卡片，最多三张，不再只显示一个，好几个一起响的时候可以一个个暂停或静音。新的卡片放在最上面，其他的不会挪位置。感谢 [Lakeland97](https://github.com/Lakeland97)。([#274](https://github.com/ZigaoWang/zigzag/issues/274))
- “设置 › 外观 › 网页缩放”可以设置所有网站默认的缩放比例，和 Chrome、Safari 一样。用 ⌘+ 或 ⌘− 缩放过的网站会保留自己的缩放，“实际大小”会回到默认值。感谢 [Lakeland97](https://github.com/Lakeland97)。([#273](https://github.com/ZigaoWang/zigzag/issues/273))
- 隐藏边栏时，用 ⌘ 点按、中键点按或“在新标签页中打开链接”在后台打开的链接，会在边栏那一侧短暂显示一条提示，带着新标签页的图标和标题。点一下就切到那个标签页。感谢 [Lakeland97](https://github.com/Lakeland97)。([#272](https://github.com/ZigaoWang/zigzag/issues/272))
- “历史记录”菜单更像 Safari 了：“最近关闭”里列出最近关掉的标签页和窗口，可以挑一个重新打开；下面是今天访问过的网页，再往下是过去七天每天一个子菜单。点网页会在当前标签页打开，按住 ⌘ 点会在新标签页打开。感谢 [Lakeland97](https://github.com/Lakeland97)。([#271](https://github.com/ZigaoWang/zigzag/issues/271))
- ⌘T 的命令栏可以拖到窗口里任何地方，边栏上面也行：按住它的边缘或文字周围的空白拖动就好，和 Raycast 一样，放下后会一直待在那里。拖动时会出现参考线，标出它默认的位置，也就是窗口正中和平常的高度，靠近时会吸附上去，想放回去很容易。双击它的边缘就能回到默认位置。感谢 [miateo](https://github.com/miateo)。([#280](https://github.com/ZigaoWang/zigzag/issues/280))
- 打开“防止 WebRTC 泄露 IP 地址”后，像 Google Meet 这样一打开就要用 WebRTC 的网站，不会再一声不吭地打不开：网页上方会提示此网站尝试使用 WebRTC，但你已将其阻止，点“为此网站允许”就会允许它并重新载入网页。每个页面只提示一次，网页里嵌的框架不会提示，关掉之后这次打开 Zigzag 期间也不会再提示。感谢 [bkonia](https://github.com/bkonia) 和 [Lakeland97](https://github.com/Lakeland97)。([#276](https://github.com/ZigaoWang/zigzag/issues/276))
- “设置 › 下载”可以把某种类型的文件存到它自己的文件夹，或者存好后用 Mac 上的 App 打开，比如用“预览”打开 PDF。“打开”只对安全的类型有效：App、脚本、安装器、压缩包、磁盘映像、网页和指向别处的链接都只会存储。感谢 [Lakeland97](https://github.com/Lakeland97)。([#263](https://github.com/ZigaoWang/zigzag/issues/263))
- 打开“设置 › 外观 › 地址栏放在页面上方”后，地址变成和分屏页面一样的安静小框：网站名居中在网页上方，点一下或按 ⌘L 就在原地展开。后退、前进和刷新还在左边，阅读器、固定的扩展和“网站设置”在右边。感谢 [Lakeland97](https://github.com/Lakeland97)。([#275](https://github.com/ZigaoWang/zigzag/issues/275))
- “设置 › 标签页 › 窗口共享空间的标签页”打开后，同一空间的每个窗口会列出相同的标签页，和 Arc 一样，不再各有各的标签页。每个窗口仍然显示自己的那一个；一个网页同一时间只能显示在一个窗口中，选中在另一个窗口里打开着的标签页时会出现“在此显示”，点一下就把它原样带过来，不用重新载入。打开、关闭、移动、嵌套、分组和分屏标签页，每个窗口都会同步；关闭一个窗口不会关掉任何标签页。隐私窗口仍然只有自己的标签页。打开这个设置会把各窗口的标签页合在一起，关掉则让每个窗口留下它手上的标签页，两种情况都不会丢标签页。默认关闭。感谢 [miateo](https://github.com/miateo)。([#162](https://github.com/ZigaoWang/zigzag/issues/162))
- 网站的所有请求，比如摄像头、麦克风、位置、通知、打开 App、共享屏幕和弹出窗口在哪打开，现在都用页面上方的同一张卡片，可以选“仅此一次”或“在此网站上始终允许”。拒绝也会像允许一样被记住，拒绝过的网站不会再一直问。弹出窗口会问是在当前标签页、新标签页还是 Zigzag Mini 里打开，并记住你的选择。有请求在等的网站，标签页上会有一个小点；“网站设置”会列出网站问过的所有权限，可以选询问、允许或阻止。感谢 [Lakeland97](https://github.com/Lakeland97)。([#253](https://github.com/ZigaoWang/zigzag/pull/253))
- 可以给所有网站或者单个网站关掉 JavaScript，和 Chrome 一样。“设置 › 隐私 › JavaScript”管所有网站，选“允许”或“不允许”；网站控制里的“JavaScript”一行能给当前网站单独设置，改了会重新载入网页。关掉的网站在那一行会写明，网页看起来坏了也好找原因。Zigzag 自己的页面和功能照常能用，无痕浏览窗口里的选择只对那个标签页有效，“设置 › 隐私 › 网站”里会列出每个网站的选择，可以忘掉。感谢 [Lakeland97](https://github.com/Lakeland97)。([#282](https://github.com/ZigaoWang/zigzag/issues/282))
- “设置 › 隐私 › 下载文件前先询问网站”（默认关闭）打开后，网站第一次下载会先问你，和 Safari 一样。可以对这个网站一直允许，“网站设置”里也有“下载”一行，可以选询问、允许或阻止。感谢 [Lakeland97](https://github.com/Lakeland97)。([#256](https://github.com/ZigaoWang/zigzag/pull/256))
- 在 Zigzag Mini、已安装的网页 App，或隐藏了边栏的窗口里，网站有请求在等你时，窗口边缘会出现一条柔和的线，点一下就能把窗口带到前面来回答。感谢 [Lakeland97](https://github.com/Lakeland97)。([#284](https://github.com/ZigaoWang/zigzag/pull/284))
- 网站可以始终在你选的空间中打开，就像 Arc 的 Air Traffic Control。在网站设置里设好“打开于”，或在“设置 › 空间 › 在空间中打开的网站”里添加网站，之后指向这个网站及其子域名的链接，无论来自其他 App、命令栏、地址栏还是其他空间里的链接，都会在那里新开一个标签页，并有一条小提示告诉你去了哪里。空间用的是自己的个人资料时，网站的 Cookie 也是分开的，就像 Firefox 的容器标签页。重定向、登录和网页自己的弹窗都会留在原处，无痕浏览窗口不受影响，Zigzag Mini 也一样，直到你把它的网页移到 Zigzag 里。空间被移除后，它的网站会重新在任意空间中打开。感谢 [retorquere](https://github.com/retorquere)。([#286](https://github.com/ZigaoWang/zigzag/issues/286))
- “设置 › 空间 › 新空间使用自己的个人资料”默认关闭，打开后新建的空间会自带一份个人资料，有自己的登录状态、扩展和历史记录，不用每次手动新建。个人资料以空间命名，你给空间起名时会跟着改，没有其他个人资料用这个颜色时也会用空间的颜色。空间编辑器里仍然可以选别的个人资料，已有的空间、导入的空间和无痕浏览窗口都不受影响。感谢 [pyoio](https://github.com/pyoio)。([#291](https://github.com/ZigaoWang/zigzag/issues/291))
- 没有打开网页的空间不再是纯白或纯黑，而是铺上一层很淡的空间颜色，像是边栏的浅色版。空间编辑器里新增了“背景”一行：点按“选取图像…”可以在字标后面放一张你自己的图像，点按“移除”就去掉。Zigzag 会保存一份按你的屏幕大小缩好的副本，所以就算原图被移走或删掉，图像也还在。无痕浏览窗口保持原样。
- “设置 › 密码 › 密码管理器”可以选择由谁存储和填写密码：Zigzag，或 Apple 的 iCloud 密码扩展。选择 iCloud 密码会照常弹出确认后添加这个扩展，把它的按钮固定在地址栏旁，并在这份个人资料里关掉 Zigzag 自己的存储和填写，两边不会同时弹出提示。点按扩展的按钮，输入 macOS 显示的验证码就能连接。改回 Zigzag 后，存储和填写会恢复成原来的样子，扩展会留着，不需要的话可以在“设置 › 扩展”里移除。自己从 Chrome 网上应用店添加这个扩展时，也会问一次要不要切换。“密码”窗口两种情况下都能用。感谢 [bkonia](https://github.com/bkonia)。([#248](https://github.com/ZigaoWang/zigzag/issues/248))
- 网站要求提供证书来确认你的身份时（有些单位的 Outlook、Microsoft 登录和内网就是这样），Zigzag 会像 Safari 一样从你的钥匙串里提供证书。页面上会出现一个面板，列出网站能接受的证书，写明每个是谁颁发的、什么时候过期，还有“始终为此网站使用这个证书”，默认打开，下次就不用再选了。“设置 › 隐私 › 网站”会列出每个网站用的证书，可以忘掉。证书删掉或过期后会重新询问，点“取消”就不带证书继续；无痕浏览窗口每次都会问，选择只保留到窗口关闭。要添加证书，在“钥匙串访问”里打开它的 .p12 文件就行；macOS 可能会问一次是否允许 Zigzag 使用它的密钥。感谢 [ldhieu](https://github.com/ldhieu)。([#297](https://github.com/ZigaoWang/zigzag/issues/297))
- 在边栏里点一下之后，按 ⌘A 会选中“标签页”部分的所有标签页，和 Arc、Finder 一样，可以一起关闭、移动、固定或分屏。收起的分组里和折叠起来的标签页下面的标签页不会被选中，按 Esc 取消选择。在网页、地址栏或重命名框里按 ⌘A，还是选中那里的文字。感谢 [Kevoin](https://github.com/Kevoin)。([#302](https://github.com/ZigaoWang/zigzag/issues/302))
- 归档的标签页有了自己的列表，就像 Arc 的归档。在“历史记录 › 显示归档”或命令栏里的“显示归档”打开它：自动收起的标签页按归档的日期排好，每个都写着网站和它原来所在的空间。点按一个就会在那个空间里重新打开。列表可以搜索，也可以“清除归档”，之后用提示里的“撤销”可以恢复。“设置 › 标签页 › 归档闲置的标签页”关着时，列表会说明这一点，并给出打开它的按钮。无痕浏览窗口的标签页永远不会归档。
- 标签页、固定标签页和收藏可以用你自己的图像当图标。在它的菜单里点“更改图标…”，下方的“选取图像…”可以选 1 MB 以内的 SVG、PNG、JPEG、HEIC、PDF 或 ICNS 文件，“使用网站图标”会换回网站自己的图标。Zigzag 会存一份自己的副本，原文件移走或删掉图标也还在；SVG 会安全地绘制，不运行脚本，也不从别处载入任何东西。感谢 [bkonia](https://github.com/bkonia)。([#303](https://github.com/ZigaoWang/zigzag/issues/303))
- “拷贝链接”会去掉 utm_source 这类跟踪参数，粘贴到支持富文本的地方时会是带网页标题的链接。
- 新增“隐藏元素”，类似 Arc 的 Boosts，可以把网站上你不想看到的部分藏起来。在“网站设置”的 ⋯ 菜单里选它，把指针移到横幅、侧栏或弹窗上点一下，它就不见了，以后每次打开这个网站也不会再出现。完成后按 Esc。“网站设置”会显示隐藏了几个，点“全部恢复”就能找回来，在“设置 › 隐私 › 网站”里也能忘掉。在无痕浏览窗口里隐藏的，只保留到窗口关闭。
- “网站设置”的 ⋯ 菜单里新增“编辑样式…”，可以给网站写你自己的 CSS，类似 Arc 的 Boost：边输入页面边变，以后每次打开都在。留空就是关闭。只能写普通 CSS，不能导入其他样式表，也不能有脚本或网址，所以粘贴来的样式不会载入或发送任何东西。网站有自定样式时，“网站设置”会多一行“自定样式”，“设置 › 隐私 › 网站”里会标成“已自定样式”，可以忘掉；无痕浏览窗口里的样式只保留到窗口关闭。

### 修复
- 在 macOS 15 上，Bitwarden 能用了，不会再一打开就说不支持 WebAssembly。macOS 15 自带的 WebKit 会忽略扩展运行 WebAssembly 的许可，Bitwarden 的密码库代码离不开它，于是被拒绝了。现在 Zigzag 会用这个 WebKit 认得的写法给这类扩展这个许可，脚本能从哪里载入的限制不变。macOS 26 及以后的版本不受影响。感谢 [ldhieu](https://github.com/ldhieu)。([#298](https://github.com/ZigaoWang/zigzag/issues/298))
- 高刷新率屏幕上滚动和动画更流畅了。网页现在按屏幕的完整刷新率绘制，在 ProMotion 屏幕上每秒最多 120 次，和 Chrome 一样，不再最多 60 次；以前网站自己的平滑滚动、动画和随滚动移动的内容看起来会一顿一顿的。想换回原来的刷新率，可以在“设置 › 开发者 › 功能标志”里打开 Prefer Page Rendering Updates near 60fps。
- 顶部有一条深色导航栏的浅色网站（比如 star-history.com），在深色网页关闭或没有生效时，不再显示成一半深色：深灰色的字压在深色背景上，输入框和图表却是白的。Zigzag 之前把这条深色栏当成了整个网页是深色的，之后每次都在深色背景上载入这个网站，所以把网站的“深色网页”一行设为“关”也没用。已经被当成深色的网站，下次打开时就会恢复正常。
- 在“编辑 › 拼写和语法”或文本框的右键菜单里关掉“自动纠正拼写”后，所有网页、窗口都会记住，重新打开 Zigzag 也一样，和 Safari 一样，不再只对关掉它的那个网页有效。“键入时检查拼写”“检查拼写和语法”和“编辑 › 替换”里的选项也是如此。在你选择之前，网页会跟随 Mac 的设置纠正拼写，也就是“系统设置 › 键盘 › 文本输入”里的设置。感谢 [abclint](https://github.com/abclint)。([#296](https://github.com/ZigaoWang/zigzag/issues/296))
- 边栏里分屏的那一行像标签页一样显示每个页面的标题：每个页面各占一样宽的一段，带图标和标题，中间用细线隔开。关闭按钮和标签页一样，鼠标指上去才出现；在当前的分屏里，你正在用的那个页面标题颜色更深。侧边栏太窄放不下标题时，每个页面只显示图标。
- 从 Arc 导入时，收藏会留在所显示空间所属的个人资料中，不再混入从其他 Mac 同步来的收藏或旧列表。每份个人资料里的同一页面只会添加一次。感谢 [adagradschool](https://github.com/adagradschool)。([#290](https://github.com/ZigaoWang/zigzag/pull/290))
- 全屏时，显示边栏并打开“无边框页面”的情况下，网页碰到屏幕边缘的角现在是直角，不再是圆角、在右上角和右下角露出一小块边栏颜色的三角，没有打开网页或网页载入时最明显。在窗口里，网页的圆角跟着窗口本身的圆角走，不管 macOS 把窗口画得多圆。感谢 [alextend](https://github.com/alextend)。([#283](https://github.com/ZigaoWang/zigzag/issues/283))
- HLTV（hltv.org）不再显示博彩广告：网页两侧的广告栏、点一下就会打开博彩网站的背景图，以及标志旁边和侧栏里的横幅和赔率框都去掉了。新闻、比赛、比分和视频照常。感谢 [alextend](https://github.com/alextend)。([#283](https://github.com/ZigaoWang/zigzag/issues/283))
- 全屏时，跟着菜单栏一起出现的关闭、最小化和全屏按钮后面又有了一条栏，隐藏边栏时不会再直接浮在网页上。
- 输入网址时不带 http:// 或 https://，比如开发服务器用的 localtest.me:3000，如果网站无法通过安全连接访问，就会改用 http 打开，和 Chrome、Safari、Firefox 一样。Zigzag 仍然先试 https，只有安全连接完全没有回应时才改用 http：遇到证书警告不会绕过，要求只能通过安全连接访问的网站也不会。粘贴、拖到地址栏或从选中的文字打开的网址也是这样。([#252](https://github.com/ZigaoWang/zigzag/issues/252))
- 安全加固：网站作为下载发送的页面一定会被保存，不会当成它的网页显示；扩展只能替换它自己下载的文件，被替换的文件会移到废纸篓；页面重新载入时被重定向到别处，地址栏仍然显示你正在看的页面；为某个网站存下的用户名和密码只会在这个网站自己的页面上发送，不会发给嵌在页面里的其他网站内容；来自 Chrome 应用商店的扩展只有经过商店本身签名才会安装，和 Chrome 一样；扩展自己的监听器不会收到它的用户脚本发出的消息；按下“停止”后，AI App 的操作不会再生效；拷贝的密码和密钥不会进入剪贴板历史，Zigzag 退出时会被清除；锁定屏幕时“密码”会锁上；网站规则只允许短 PIN 时，不会给它“强密码”；网页截图和标签页历史只有你自己能读取；每个 PDF 都在它自己的沙盒辅助进程里打开。
- 在每个页面上不停重新连接自己的扩展（比如两个 Sound Booster 扩展）不再让 Zigzag 一直忙碌。这样持续几秒后，Zigzag 只让它在那个页面上隔一段时间才试一次，在扩展日志里记一次，并说出是哪个扩展，用“关闭…”可以只在那个网站上关闭它，或者在所有网站上关闭它。其他扩展，以及这个扩展在其他页面上，都不受影响。
- 小播放器会跟着短视频连播走，比如抖音：下一个视频开始播放时会切过去，不再显示黑屏。感谢 [alextend](https://github.com/alextend)。([#267](https://github.com/ZigaoWang/zigzag/issues/267))
- 从 Arc 导入会保留 Arc 的个人资料。你的 Arc 空间分布在多份个人资料里时，Arc 里自己建的每份个人资料都会变成同名的 Zigzag 个人资料（已有同名的就放进那份），连同它的空间、收藏、历史记录和登录状态；Arc 默认个人资料里的空间会放进你导入到的那份个人资料。再次导入不会重复添加，只用一份 Arc 个人资料时和以前一样。感谢 [miateo](https://github.com/miateo)。([#279](https://github.com/ZigaoWang/zigzag/issues/279))
- Proton Pass 能用了：它的窗口不再说浏览器在激活它时遇到困难、让你更新浏览器，而是直接打开登录页。它启动后会把自己的扩展接口藏起来不让别的脚本用，在 Zigzag 里这样做会让它收不到自己的消息。感谢 [JonasNowak](https://github.com/JonasNowak)。([#287](https://github.com/ZigaoWang/zigzag/issues/287))
- 导入窗口里选了 Chrome 后，“导入”按钮不再跑到窗口底下点不到。屏幕放得下时，窗口会跟着你选的内容变高；放不下时，浏览器列表和选项可以滚动，“导入”和“以后”一直留在底部。感谢 [tachebleue](https://github.com/tachebleue)。([#293](https://github.com/ZigaoWang/zigzag/issues/293))
- 网站的请求卡片（摄像头、位置、通知、弹出窗口等）现在会跟着下面的网页变成浅色或深色，和网页上方的栏一样，“仅此一次”的菜单也一样。以前在浅色的空间里，网站是深色的或者 Mac 开着深色模式，它还是浅色的。卡片显示时网页变了，它也会跟着变。感谢 [Lakeland97](https://github.com/Lakeland97)。([#300](https://github.com/ZigaoWang/zigzag/issues/300))
- 后台的标签页正要进入睡眠或被关掉时，如果它的网站刚好把它转到另一个网站，Zigzag 不会再意外退出了，之前就有一次是在 Mac 唤醒后一两分钟发生的。网页还在载入的标签页现在会等它载入完再睡眠，Zigzag 不再需要的网页也会稍等一下再关掉，不再和 WebKit 撞在一起。感谢 [rcoopr](https://github.com/rcoopr)。([#305](https://github.com/ZigaoWang/zigzag/issues/305))
- 更新现在只在一个地方显示：边栏底部的卡片。“检查更新…”之后，卡片会显示下载进度和已下载多少，接着是准备更新，准备好后出现“重新启动”，不再同时弹出提示和卡片说同一件事。卡片会显示完整的版本号；边栏隐藏时，它会出现在窗口的同一个角落。
- 点击登录框下方 iCloud 密码的“启用密码自动填充”，现在会和点它的按钮一样打开输入验证码的地方，不再没有反应。感谢 [bkonia](https://github.com/bkonia)。([#248](https://github.com/ZigaoWang/zigzag/issues/248))
- Mac App 可装可不装的扩展（比如 Better Passwords）不装 App 也能正常用了：不再显示“Invalid call to runtime.connectNative()”，Zigzag 也不再提示它需要配套的 App。感谢 [bkonia](https://github.com/bkonia)。([#248](https://github.com/ZigaoWang/zigzag/issues/248))

## [0.9.1] - 2026-11-16

新增防止 WebRTC 泄露 IP 地址；“清除”更聪明，分屏浏览当作整体，按之前就能看到会关闭哪些；收藏会显示自己的状态，空间名称滚动时留在顶部；大量安全加固；全应用的文字和控件都对齐到像素。

### 新功能
- “设置 › 隐私”里新增“防止 WebRTC 泄露 IP 地址”：使用代理或 VPN 时，网站无法再通过 WebRTC 得知你的真实 IP 地址。打开后，除了你允许的网站，其他网站都不能用 WebRTC：每个网站的“网站设置 › 权限”里都有 WebRTC 一行，没有 WebRTC 的网站发起通话时会询问是否“允许并重新载入”。允许之后，Meet、Zoom、Teams 和 Discord 的通话都能正常使用。默认关闭；无痕浏览窗口也遵循这个设置，但不会记住你在其中允许的网站。([#229](https://github.com/ZigaoWang/zigzag/issues/229))
- 选中一段是网址但不是链接的文字（比如帖子里的 example.com）后右键点按，会有“打开”和“在新标签页中打开”，和 Chrome 的“转到”一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#234](https://github.com/ZigaoWang/zigzag/issues/234))
- 开发者工具的 ⋯ 菜单、“显示 › 开发者”和命令栏里新增“停用图像”和“停用样式”，可以看看处于开发者模式的页面在没有图片或没有 CSS 时是什么样。和其他选择一样，它们只对那个标签页有效，只是页面打开的标签页会和它共用“停用图像”：在任何一个里打开或关闭，两个都会跟着变，⋯ 菜单里也都显示出来。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- 在“设置 › 标签页”里打开“离开 Zigzag 时显示小播放器”后，正在看视频时切到别的 App 或别的桌面（停留一小会儿以上），视频会在 Zigzag 的小播放器里继续播放，浮在其他 App 上面。回到它的标签页，视频就回到页面里；回到别的标签页，它会继续播放，直到你回到它的标签页。静音或暂停的视频、你自己打开的画中画都不受影响。默认关闭。感谢 [alextend](https://github.com/alextend)。([#238](https://github.com/ZigaoWang/zigzag/issues/238))
- 标签页分组：选中几个标签页（⌘ 点按或 ⇧ 点按它们那一行），选“将标签页编组”，或者在一个标签页上选“用标签页新建分组”，它们就会变成侧边栏“标签页”部分里的一个文件夹，和固定标签页的文件夹一样。点一下就能展开或收起，从它的菜单里重新命名，它的标签页会一直待在一起：把标签页拖到它上面或它的标签页之间就放进去，拖出来就移出，也可以把整个分组拖到别处。它的菜单里还有“取消分组”“移到空间”和“关闭分组”，“关闭分组”会关掉里面的标签页，可以撤销。重新打开 Zigzag 后分组还在，“清理”会把一个分组当作一个整体保留或关闭，分组里也能用分屏，标签页都没了的分组会自动消失。感谢 [Lakeland97](https://github.com/Lakeland97)。([#209](https://github.com/ZigaoWang/zigzag/issues/209))
- 新标签页进入侧边栏的方式和关闭的标签页离开时一样：下面的标签页往下滑出空位，新的一行一边展开一边淡入，不管是用键盘、鼠标还是链接打开的都一样。移进来的标签页、展开的文件夹和分组也是这样。开启“减弱动态效果”时只淡入。
- 地址栏放在页面上方时，会显示完整网址：网站名称是深色，其余部分是灰色，因为那里放得下；弹出窗口和 Zigzag Mini 宽度够时也一样。边栏里的地址仍然只显示网站名称。网址太长时先截掉路径的结尾，网站名称不会被截断。
- 摄像头和麦克风在“网站设置”里成了两个单独的权限：网站会分别询问，一个问完再问另一个（第一个点了不允许，或者其中一个已经被阻止，就不会再问另一个），要同时用两个的通话只有两个都允许时才能开始。之前两个都允许过的网站会保留。([#243](https://github.com/ZigaoWang/zigzag/issues/243))
- “在页面中查找”（⌘F）会一次标出页面上所有匹配项，用浅黄色（深色页面上是琥珀色），当前那一个用更醒目的橙色。页面右边缘的滚动条位置会为每个匹配项画一条刻度，一眼就能看到它们都在哪里，点一下刻度就跳到那个匹配项。页面变化时标记会跟着更新，关闭查找栏后就会消失。感谢 [Lakeland97](https://github.com/Lakeland97)。([#244](https://github.com/ZigaoWang/zigzag/issues/244))
- 其他 App 或脚本打开的链接第一次以新标签页打开时，Zigzag 会问一次要不要改为在 Zigzag Mini 中打开这类链接。点“使用 Zigzag Mini”就会打开这个设置，并把这个页面移到 Zigzag Mini 窗口里；“设置 › Zigzag Mini”里也能随时开关。([#246](https://github.com/ZigaoWang/zigzag/issues/246))
- Zigzag Mini 里也能用“在页面中查找”（⌘F），查找栏和标记都和浏览器窗口里一样。([#246](https://github.com/ZigaoWang/zigzag/issues/246))
- Zigzag Mini 会按你上次调整的大小打开。([#246](https://github.com/ZigaoWang/zigzag/issues/246))
- 更新下载好后，每个窗口的边栏底部都会显示“更新已就绪”和版本号，点“重新启动”就会更新，窗口和标签页都原样回来。关掉它的话，更新会像以前一样在退出 Zigzag 时安装；这期间“Zigzag › 检查更新…”会变成“重新启动以更新”，“设置 › 通用”里也会显示新版本已可安装。Zigzag 现在每隔几小时、以及 Mac 唤醒后都会悄悄检查更新；等待安装期间如果又出了更新的版本，会换成更新的那个。“检查更新…”的结果改用提示条显示，不再弹窗。

### 修复
- Zigzag 各处的文字都在按钮、输入框和各行里按大写字母精确居中，旁边的图标对齐，间距均匀：边栏、面板、提示、通知、“设置”、“历史记录”和其他窗口都是。之前有些地方会偏低最多一个点。
- 边栏里标签页上方的“清除”会把分屏浏览当作一个整体：只要最近用过其中任何一个页面就保留，要关就一起关，不会只留下一半；有页面在播放或带着固定标签页的分屏浏览也会保留。嵌套着其他标签页的标签页会和它们一起保留或关闭，折叠起来的也一样。几分钟前才离开的标签页，不再算作“有一阵子没用”。
- 指针移到“清除”上，或用 Tab 键移到它上面时，它要关闭的标签页会变暗，并直接说明要做什么，比如“关闭 3 个有一阵子没用的标签页”或“关闭最后 2 个标签页，空间将变为空”。每点一次，关掉的标签页一消失，就会显示下一次要关闭哪些。分屏浏览的那一行会整行一起变暗，随时间淡出时也按其中最近用过的页面来算。
- 在使用浏览器自带视频控件的网站上，小播放器里暂停的视频不会再把网页自己的控件叠在卡片的控件上。([#230](https://github.com/ZigaoWang/zigzag/issues/230))
- 网站还没有请求过任何权限时，“网站设置”的“权限”页会说明这一点，不再是空白一页；没有可重置的内容时也不再显示“重置权限”。([#232](https://github.com/ZigaoWang/zigzag/issues/232))
- 页面还在载入时点按“阅读器”，会等页面载入完成后再打开，不再在空白页面上提示没有文章。再点按一次可以取消。([#233](https://github.com/ZigaoWang/zigzag/issues/233))
- 翻译中文维基百科的页面时，会按简体中文翻译一次，翻译完成后提示已翻译。页面上的繁体中文文字（比如语言变体菜单）不再触发第二次翻译、弹出 macOS 的“下载语言以翻译”窗口，这个网站接下来的繁体页面也不会。现在只有在你要翻译的页面语言还没有下载到 Mac 上时，才会出现下载窗口。([#231](https://github.com/ZigaoWang/zigzag/issues/231))
- Apple Store 结账页面的付款方式里只显示一个 Apple Pay 标志，不再把 Apple Pay 标志和 Apple 标志加“Pay”文字叠在一起。([#235](https://github.com/ZigaoWang/zigzag/issues/235))
- 加强了网页、弹出窗口、链接、下载、地址显示和安全连接方面的安全性。
- 滚动边栏时，空间名称会一直留在顶部，和 Arc 一样；列表滚动时名称下方有一条细线，下面的行从名称下面经过，不会透出来。
- 收藏夹会显示哪些已经打开，和标签页一样：已打开的收藏是更亮的方块，带一圈细边，没打开的保持原样，图标始终保持原色；当前所在的那个是选中标签页的卡片样式。
- 收藏离开了原来的页面时会显示出来，和固定标签页的“原页面 / 当前页面”一样：方块上显示当前页面的图标，角上是收藏自己的小图标；指针移上去会同时显示两个名称，右键菜单里的“回到收藏的页面”可以回去，分屏收藏也一样。
- 指针移到标签页或固定标签页上、出现关闭或返回按钮时，标题不再移动或被截得更短：按钮显示在标题淡出的末尾上。
- 在 Zigzag Mini 里点“在…中打开”，页面移到一个刚打开、还显示着命令栏的窗口时，命令栏会关闭，不再挡在页面上。
- 弹出式窗口顶部栏里的窗口按钮现在垂直居中，页面一直铺到窗口底边，不再露出一条顶部栏颜色的细边；不安全的页面也和地址栏一样用打开的锁标出。
- 打开“防止 WebRTC 泄露 IP 地址”后，“网站设置”不再把每个网站都算作已阻止 WebRTC，也不再为此显示“重置权限”。“权限”里仍有 WebRTC 一行，可以在通话前先允许；网站还没请求过任何权限时，这一行上方会照常说明。([#229](https://github.com/ZigaoWang/zigzag/issues/229))
- 在小播放器里暂停后，边栏的“正在播放”卡片会保留，并显示“播放”，直到视频离开小播放器；暂停时即使指针不在上面，小播放器也会显示播放按钮。卡片和小播放器上的播放按钮现在播放和暂停的方式一致。
- “正在播放”卡片的长标题现在和边栏各行一样在末尾淡出，不再用省略号截断；“下载”面板里的“打开下载文件夹”也和上面的文件名对齐了。
- “显示所有标签页”打开时，会随 Zigzag 的其他部分一起切换深色或浅色，不再在白色文字后面保留浅色背景。卡片显示的也是网页现在的样子，而不是切换深浅色之前拍的截图。
- 空间编辑器显示跟随 Mac 的空间时，“明暗”和边栏上的颜色一致：白天浅、夜里深；编辑器开着时切换浅色或深色，它也会跟着变。
- “设置 › Zigzag Mini”里，“新建 Zigzag Mini”这一行的高度刚好容下一行说明，按键也在行的正中。
- “历史记录”页面上，“清除历史记录”和下面的时间对齐；一个时段只有一个网站时，不再把页数显示两次。
- “设置 › 快捷键”里，“进入全屏幕”会和菜单栏一样显示地球仪键加 F，不再只显示一个 F。
- 简体中文里，“外观”和“隐私”中两句话之间不再多出一个空格，“开发者模式”的说明也不再把“开启”拆到两行。
- 深色模式下，关闭状态的开关不再几乎融进页面，而是像 macOS 的开关一样，用比页面更浅的灰色轨道。
- 同一组设置里的菜单宽度一致，上下对齐，比如“外观”里的“边栏大小”“每行收藏数”和“深色网页”。
- 没有更新过时（比如用新的数据文件夹第一次打开 Zigzag 之后），“通用”里不再显示“恢复到上次更新之前”。
- Zigzag 少用了约 9 MB 内存：只允许安全连接的网站列表改为在需要显示证书警告时直接查找，不再在启动时整个读入。
- VoiceOver 会读出 Zigzag 自己的按钮、开关、菜单和各行的名称，比如“后退”“下载”或标签页的标题，也会说出哪个是当前标签页。之前它们被读成以图标命名的图片，有的甚至没有名称。
- “新功能”现在显示在网页上，位于网页上方那一栏的下面，不再压住地址和开发者工具。
- 从边栏打开的扩展弹出窗口会留在窗口里，不再伸出窗口左边。
- 引导里“没有找到其他浏览器”的提示现在在卡片里居中。
- “安装为应用”的名称输入框在浅色模式下也会显示可以输入的状态，和深色模式一样。添加扩展的面板里，网站名称不再在连字符处断成两行。
- Mac 使用浅色模式时，在无痕浏览窗口里打开“显示所有标签页”，不再每次都给在后台载入的每个标签页重新拍一张预览图。
- 边栏在右侧时，从地址栏下方打开的“网站设置”会在调整窗口大小时一直留在地址栏下方，不再被窗口边缘截掉。
- 扩展固定在地址栏里的按钮打开的弹出窗口，在地址栏移动后改变大小时，也会一直留在按钮下方。
- 网站的证书是自己签名的（比如通过 192.168.1.1 打开的路由器）时，警告会说明证书是自签名的，不再说证书属于另一个地址。为某个 IP 地址签发的证书，现在也算作属于这个地址。
- 英文里两个句子连在一起时，如果第一句以右引号结尾，中间的空格会保留。
- 从无痕浏览窗口打开的弹出窗口，在打开它的标签页关闭后，仍然沿用那个标签页里对 WebRTC 的选择。
- 用旧语言代码标注的页面（比如希伯来语的 iw、印度尼西亚语的 in），会按正确的语言提供翻译。
- 深色模式下，用空间颜色填充的按钮（比如网站权限提示里的“允许”、“新功能”里的“完成”）现在用深色文字，不再是看不清的白字。
- 翻译网页的提示不会再出现在“历史记录”或“设置”上。
- 网站的权限提示和“要存储密码吗？”会在页面顶部轮流出现，不再叠在一起；有提示时出现的通知会显示在它下方。切换标签页时“新功能”会关闭，打开“安装为 App”等表单时它也会让开，不再压在下面。
- 简体中文的措辞在“设置”、“网站设置”和欢迎窗口中读起来更自然。
- 欢迎窗口里的“日历”和“云端硬盘”，以及开发者工具里的“笔记本电脑”、“台式机”和“全高清”网页尺寸，现在都用你的语言显示。
- 显示错误页面（比如证书警告）的标签页会显示警告图标，不再沿用上一个页面的图标。
- 暂时不能用的按钮（比如空间编辑器里的“使用默认颜色”），文字依然清楚可读。
- “历史记录”会用 PDF 的文件名来列出它，不再只显示网站名。
- 网址里没有文件名的 PDF（比如下载链接）在标签页和“历史记录”里会用网站给它的名称，网站没给名称时用网站名，不再用网址的最后一段。
- 页面还在载入时设为收藏或固定的标签页（比如正在跳转到首页的 en.wikipedia.org），载入完成后不再显示为离开了原来的页面。真的离开了原来页面的收藏，在新页面的图标出来之前显示自己的图标，不再显示占位图标。
- “设置 › 密码”里关闭“填写存储的密码”后，或者开着 Bitwarden、1Password 这类密码管理器扩展时，登录输入框里不再显示钥匙图标，它之前会盖住扩展自己的图标。([#236](https://github.com/ZigaoWang/zigzag/issues/236))
- 边栏底部的空间图标在每种“边栏大小”下都会跟着变，“小”和“中”都比以前大一点；空间很多时图标也保持这个大小，放不下就左右滚动，不再缩小。感谢 [alextend](https://github.com/alextend)。([#238](https://github.com/ZigaoWang/zigzag/issues/238))
- DeepSeek 不会再让你检查浏览器插件了，包括广告拦截还没拿到规则列表时就打开的标签页，以及装了广告拦截扩展的情况。拦截开着时，它被拦下的遥测请求总会得到一个空回应，什么都不会发出去。([#208](https://github.com/ZigaoWang/zigzag/issues/208))
- 没有选中输入框时按删除键，页面不会再后退了，和 Safari、Chrome 一样。在侧边栏选中多行时，删除键仍会移除这些行。
- 面板、菜单、提示、表单和网页对话框的出现与消失用的是同一套平静、一致的动画。网页对话框像其他表单一样淡入淡出，表单和速览背后的暗色随它们一起淡入淡出，标签页预览和密码菜单从所属的位置展开，关掉后马上点击会直接点到下面的内容，并遵循“减弱动态效果”。
- “历史记录”会在一天的时段变化时另起一个标题，浏览了一整天后，晚上的页面不会再列在“昨天上午”下面。
- Downie 等只在安装时添加右键菜单项的扩展，退出并重新打开 Zigzag 后菜单项还在，和 Chrome 一样。点按 Downie 的按钮会把页面发给 Downie（会先询问），不会再打开扩展的设置；询问来自你所在的网站，所以在那里选“始终打开”就不用每次再问。([#239](https://github.com/ZigaoWang/zigzag/issues/239))
- 开启“防止 WebRTC 泄露 IP 地址”后，每个网站只会问一次是否允许通话：点“不允许”会存成这个网站的“阻止”，关掉的询问在下次打开 Zigzag 前，任何标签页都不会再问。开关一直在“网站设置”里。
- 在页面上轻扫前进或后退时，页面旁边露出的是一块素净的灰色底，浅色深色都适配，页面边缘带一道柔和的阴影，不再露出一条取自页面颜色、可能带着奇怪色块的边。圆形箭头也一直留在页面卡片里，不会悬到侧边栏、另一个分屏或窗口边缘外面。
- 1Password 已经能在 Zigzag 里用时，不会再提示你在 1Password 里添加 Zigzag。只有 1Password 真的拒绝连接时才会提示，本次连上过一次后就不再出现。
- 切换标签页或页面载入时，左上角的窗口按钮会稳稳待在原处，之前绿色的那个会往左上方闪跳一下。
- 脚本或其他 App 打开 Mac 上保存的网页（比如 Python 用 `webbrowser.open("file:///…/plot.html")` 打开的图表）时，会在 Zigzag（或 Zigzag Mini）里打开，不再没反应。只限 HTML、SVG 和 PDF 文件，不会打开文件夹或其他文件。
- 翻译页面时，夹着英文名称的中文、日文、俄文等标题或短句（比如标题为“类似Little Arc功能”的 GitHub 议题）也会被翻译，不再因为看起来有点像英文而保持原样。
- Zigzag Mini 里的登录页把你送回打开它的 App 后，等那个 App 打开，Zigzag Mini 就会关闭；直接跳到某个 App 的链接也不会再留下一个空的 Zigzag Mini 窗口。([#246](https://github.com/ZigaoWang/zigzag/issues/246))

- 打开“双页”时，只有一页的 PDF 会居中显示，不再像书的第一页那样单独靠右。
- 用“使用强密码”生成的强密码会一直留在“密码”里，直到同一账户有更新的强密码取代它，不管网站要多久才确认。还没确认的强密码不会再在两周后被删除。
- 在没有表单的页面上，“用‘我的名片’填写”会填写你所在输入框周围的姓名、电子邮件和地址输入框，网页自己组件里的输入框也能填写。页面上没有能填写名片信息的地方时，会提示你。
- 密码菜单一打开，就能用方向键在各行之间移动，只有 Return 键要稍等一下。
- “从文件夹安装…”和应用自带的扩展，会在“设置”所在的窗口里显示确认窗口，不会出现在别的窗口里；只开着“设置”时也不再没有反应。
- 你在页面上点按、扩展在这个页面上的脚本把这次点按传过去时，扩展就能打开它的边栏面板，和 Chrome 一样。
- 扩展的后台可以连接 Mac 上的应用，或者它的清单里列出的网站，和 Chrome 一样。
- 从文件夹安装的扩展，会保留之前连接配套应用的权限。
- AI 应用耗时较长的工具调用，不会再因为期间打开了很多其他连接而被中断。
- 另一个应用占用了 AI 应用的端口时，Zigzag 只会在密钥可能已经给过 AI 应用的情况下才更换密钥，不再每次启动都换。
- 你要去的文件总会下载，哪怕紧接着另一个下载：粘贴后重定向到文件的链接、“5 秒后开始下载”的页面，或直接打开文件的弹出窗口。网页自行一个接一个地开始下载仍会被拦下，现在会有提示说明，而不是什么都不发生。
- 网站请求摄像头或麦克风时，不再先询问是否使用 WebRTC 并重新载入页面：只有网站发起通话时才会询问 WebRTC。
- “防止 WebRTC 泄露 IP 地址”也覆盖弹出窗口，每个都按它所在网站的选择；在弹出窗口里发起通话时，会在打开它的窗口里询问。
- 侧边栏里过长的标题在末尾淡出，平时和指针移到上面时都一样，不再从“…”变成淡出。
- 停在收藏或固定标签页上时，“清除”的提示写“关闭全部 2 个标签页”，因为这些标签页都不是你正在用的；只关闭一个分屏浏览时按一个来说，例如“关闭另一个分屏浏览”。
- 阅读器等待页面载入时，在另一个标签页按阅读器会为那个标签页打开，而不只是取消等待。
- 对选中的文字使用“打开”时，保留属于网址本身的括号，例如 en.wikipedia.org/wiki/Mercury_(planet)。
- 网站询问是否打开 App 时，不再因为另一个网站几秒前刚问过而要等待。
- 在自己解析地址的 HTTP 代理后面，深色网页也能读取页面的样式表。
- 翻译提示只属于它所针对的页面：切换到别的标签页或前往其他页面时，提示会消失，英文页面不会再因为上一个标签页而提示“此页面为中文”。页面自己标明了语言时，除非大部分文字明显是另一种语言，否则以它标明的为准，所以引用了一些中文的英文文章仍然算英文。翻译提示和旁边的查找栏现在一样高，在同一条线上。
- 证书警告的“详细信息”会说明真正的问题：证书已过期（以及过期的日期）、尚未生效、属于另一个地址、由网站自己签发，或者颁发者不受你的 Mac 信任。之前过期的证书会被说成属于另一个地址。
- PDF 只在网页也会变暗的时候变暗：取决于“设置 › 外观”里的“深色网页”或这个网站的“深色网页”选择，并跟随窗口自己的浅色或深色外观。在浅色窗口里打开的 PDF 不会再是深色的。PDF 工具栏里的月亮按钮仍然可以切换当前这个 PDF。
- 从边栏打开的“网站设置”与上方的地址栏左右两边完全对齐，下面的收藏不会再从它的角落露出来。
- 证书页上的 SHA-256 指纹按字节对整齐分行，每行都以冒号结尾，不会再有以冒号开头的行。
- 指向下载项或在命令栏里移到某一行时，过长的文件名和标题不会再被截得更短；被截断的下载文件名会在提示中完整显示。“网站设置”里的“不安全”和扩展安装失败的提示在浅色背景上更清楚；没有扩展的个人资料不再显示“0 个扩展”。
- Zigzag 重新打开的窗口从第一帧起就显示它的标签页、地址和分屏，不会再先闪一下空白的地址栏。
- “切换空间…”（⌥⌘S）列表里的空间名称在行中垂直居中。
- “检查更新…”不会再一直显示“正在检查更新…”：它会给出结果，或者提示在一分半钟内消失；已准备好的更新只会为 Zigzag 真能拿到的更新版本让路。
- 在 YouTube、X 或直播聊天这类一直在变的页面上，“在页面上查找”耗电更少，你在别的窗口时它会暂停。
- 扩展在你选中文字时给右键菜单项起的标题不会再存到磁盘上，来自隐私窗口的内容一概不存，保存菜单项也不会再拖慢 Zigzag。
- 直接放在个人文件夹里的文件打开成网页后，只能读取这个文件本身，读不到旁边的文件。
- 打开阅读器时，在 ⌃Tab 切换器显示期间按 Esc，会收起切换器并保持阅读器打开，不会再把下面的阅读器关掉。⌃Tab 切换器和“显示所有标签页”里，处于阅读器的标签页显示的是你看到的文章，而不是下面的原网页。
- 边栏里的“正在播放”在视频播放时显示“暂停”，暂停时显示“播放”，迷你播放器里静音或无声的视频也是如此；你在网页、迷你播放器或媒体键上播放或暂停时，它会跟着变。
- 关掉 macOS 的“下载语言”面板而没有下载后，翻译网页会说明这种语言还没有下载，并提供“翻译”按钮再次打开面板，而不是让你稍后再试。
- “已存储密码”在“要存储密码吗？”提示收起后还会停留足够久，让你看得到；带“撤销”的提示，比如关闭了 3 个标签页、移除了固定网页或清除了历史记录，会停留 7 秒而不是 4 秒，指针停在上面时停留更久。
- 广告拦截的网站过滤规则会等所有过滤列表和它们的脚本都下载完，再一起构建。以前第一次打开时，可能会提早用已经下载好的列表和 App 里自带的 Zigzag 修复列表先构建一次，之后再重新构建。([#129](https://github.com/ZigaoWang/zigzag/issues/129))
- 更新暂时无法安装时，“重新启动以更新”会提示无法检查更新，而不是没有任何反应。
- “在页面上查找”也会标出你展开某个部分（比如折叠面板或“显示更多”）后出现的文字里的匹配项，不只是网页新加的文字。
- 在边栏里右键点按网页时，它的预览不会再出现在菜单旁边。
- 点按“使用 Zigzag Mini”后按 ⌘Z 会撤销整个选择：网页回到它的标签页，其他 App 里的链接也重新在标签页中打开。
- 边栏里的文件夹展开和收起时，里面的网页会像手风琴一样一起展开、一起收起，下面的行不会再滑到这些网页上面。
- 本身就是深色设计的网站，把它的“深色网页”设为“关闭”后，载入时不会再闪白，页面上方的栏也不会在页面画出来之前一直是白色：Zigzag 见过它是深色之后，就会用它自己的深色来载入。浅色网站的载入方式不变。([#250](https://github.com/ZigaoWang/zigzag/issues/250))

## [0.9.0] - 2026-11-14

分屏浏览最多放四个页面，网站可以安装成独立的应用，边栏可以放在左边或右边，标签页在窗口之间移动时保持原样。深色网页改用 Dark Reader，广告拦截加入了 uBlock Origin 的过滤列表，Cookie 弹窗会自动帮你拒绝，“网站设置”也重新做了，网站的图片和 PDF 都放在沙盒里的小程序中读取。

### 新功能
- 边栏底部的“正在播放”卡片可以隐藏了：指针移到上面，点按末尾的关闭按钮，或右键点按它选“隐藏”。标签页会继续播放；等那个标签页打开别的页面，或者有别的标签页开始播放时，卡片会再出现。卡片现在和标签页的行一样排列，高度、对齐和按钮都相同，也跟随“设置 › 外观 › 边栏大小”。([#223](https://github.com/ZigaoWang/zigzag/issues/223))
- 离开标签页时，小播放器会从视频的位置变出来，不再是落定后才突然出现在角落。不知道视频位置时，它会从自己所在的角落出来。([#224](https://github.com/ZigaoWang/zigzag/issues/224))
- 小播放器的按钮在指针移到上面时都会亮起，按下时也会有反馈，和 Zigzag 的其他按钮一样，和网站名称用同样的底色，在任何视频上都看得清。([#224](https://github.com/ZigaoWang/zigzag/issues/224))
- 小播放器可以在它的右键菜单里用“关闭小播放器”关掉；视频会在原来的标签页里继续播放，提示会告诉你在哪里重新打开，也可以撤销。“设置 › 标签页”里的设置现在叫“切换标签页时显示小播放器”。右键点按小播放器还有回到网站、播放或暂停、最小化和关闭。([#224](https://github.com/ZigaoWang/zigzag/issues/224))
- “网站设置”在网站名称下方用一行小字显示连接是否安全，不再单独占一行：安全时显示“安全连接”，不安全或部分安全时以橙色显示。点按它仍会显示证书。([#221](https://github.com/ZigaoWang/zigzag/issues/221))
- Zigzag Mini 的红绿灯后面有了“后退”“前进”和“重新载入”，和浏览器窗口一样：没有可去的页面时，“后退”和“前进”会变暗；页面载入时，“重新载入”会变成“停止”；右键点按“后退”或“前进”会列出那个方向的页面。([#213](https://github.com/ZigaoWang/zigzag/issues/213))
- 你的扩展直接放在“网站设置”里，在操作按钮下面，不再单独占一页：点按一个扩展会打开它的弹出窗口或运行它，和它的工具栏按钮一样，上面也有它的标记。在当前网站上不起作用的扩展（没有访问权限、设为“在你点按它时”，或扩展在此网站上已关闭）会变暗，指针移到上面会说明原因；右键点按可以打开它的菜单。“扩展”标题可以把它们折叠成一排前几个图标，每个仍然一点就能用，也可以再展开；不超过三个时每个占一行并显示名称，更多时排成一格格图标，指针移到上面会显示名称。扩展不超过四个时默认展开，更多时默认折叠，你选过之后就按你的选择。是否在某个网站上运行扩展的开关，现在和“此网站”的其他开关放在一起。([#215](https://github.com/ZigaoWang/zigzag/issues/215))
- 右键点按网页或边栏里的标签页，就有“翻译成中文”（你阅读的语言），翻译后变成“显示原文”，不用再打开“网站设置”。无论 Zigzag 认为网页是什么语言都会翻译，网页上没有需要翻译的内容时也会告诉你。Zigzag 也能认出更多其他语言的网页：它看的是你能看到的段落，而不是网站的菜单或网页自称的语言；对文字出现得晚、或不重新载入就换内容的网页，它会再检查一次。感谢 [bkonia](https://github.com/bkonia)。([#218](https://github.com/ZigaoWang/zigzag/issues/218))
- AI 应用可以等网页准备好，也可以在网页里按键。`wait_for` 会等到某段文字或某个元素出现或消失，或者网页载入完成，最多等 30 秒；标签页关闭、载入别的网页，或你点了“停止”时，就不再等。`press_key` 会像你的键盘一样按下 Return、Esc、Tab、方向键等按键，所以 Return 会提交表单，Tab 会移到下一个栏位；按键只会到网页里，不会触发 Zigzag 的快捷键，也不会在密码栏里键入。([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- 从 Arc 导入时也会带上每个空间打开的标签页，顺序和 Arc 里一样，分屏浏览的页面仍然并排。它们要等你点按才载入，几百个标签页不会一下子全部载入，再次导入也不会把同一个标签页打开两次。导入窗口里“空间和固定标签页”旁边的“打开的标签页”可以不导入它们。感谢 [alextend](https://github.com/alextend)。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 边栏底部的空间图标变大了，并跟随“设置 › 外观 › 边栏大小”：“中”比以前稍大一些，“大”明显更大。感谢 [alextend](https://github.com/alextend)。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- “设置 › 隐私”（有多份个人资料时是“网站数据”）里的“网站存储的数据”，标题旁边新增了搜索，边输入边找到网站，匹配的部分会标出来，找不到时也会说明。每个网站会显示它存储了多少数据，列表可以按名称或大小排序，“全部移除…”会在确认后清除所有网站的数据，搜索时只清除显示的网站。要移除单个网站，把指针移到它那一行，点按出现的废纸篓，和其他设置行一样。 ([#207](https://github.com/ZigaoWang/zigzag/issues/207))
- “设置 › 开发者”的最后新增“功能标志”，像 Safari 的“开发 › 功能标志”一样，列出这台 Mac 上 WebKit 提供的功能标志：每个都有开关、WebKit 给它的名字和一行说明，分在“稳定”“预览”“可测试”和“开发者”下面，“成熟”“不稳定”和“内部”收在“全部显示”里，还可以按名字或键搜索。只有你改过的功能标志会被记下，并标上“已更改”，其他的都跟随 WebKit 的默认设置；“恢复默认设置”会把它们全部还原。更改会应用到之后打开或重新载入的页面，旁边有“重新载入所有标签页”。开发者模式打开时才会显示。感谢 [micsama](https://github.com/micsama) 提出这个想法，感谢 [vandenbulckjean](https://github.com/vandenbulckjean) 做的开发者设置。([#173](https://github.com/ZigaoWang/zigzag/issues/173))
- 发行说明跟随 App 的语言；0.9.0 及之前的几个版本有了中文发行说明。
- 空间的编辑面板（新建空间时也会打开）会说明：同一份个人资料中的空间共用登录状态、历史记录和扩展。它的“个人资料”菜单里有“新建个人资料”，一点就给这个空间建一份自己的个人资料，并以空间命名。有多份个人资料时，空间切换器和空间的右键菜单也会像边栏一样显示每个空间用的是哪份个人资料。感谢 [spongehah](https://github.com/spongehah)。([#201](https://github.com/ZigaoWang/zigzag/issues/201))
- 开发者模式改为在“网站设置”的 ⋯ 菜单、命令栏或“显示 › 开发者”（⌥⇧⌘D）里选“开启开发者模式”来开关，“网站设置”的列表里不再另有一个开关，那个列表是给所有人用的。感谢 [Lakeland97](https://github.com/Lakeland97)。([#198](https://github.com/ZigaoWang/zigzag/issues/198))
- “网站设置”里的“深色网页”从两个开关变成了一个下拉菜单：“自动”跟随“设置 › 外观 › 深色网页”，“打开”和“关闭”不管设置怎样都只对这个网站生效，“强制深色”会把看起来已经是深色的网站也画成深色。选“自动”时，下面会写出现在是开还是关。以前做过的选择保持不变。感谢 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 为某个网站关闭“深色网页”时，会让它显示浅色外观，所以跟随 Mac 浅色或深色的网站，即使 Mac 是深色的也会显示浅色。没有打开深色网页的地方，网页跟随 Mac 的浅色或深色，而不是空间的颜色或无痕浏览窗口的颜色。你在网站自己的设置里选的主题由网站保存，会保持你选的样子。感谢 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- “打开 App”现在是一项网站权限，和摄像头一样。网页想打开某个 App（比如 App Store 或 Zoom）时，Zigzag 会询问你，可以选“打开”（仅这一次）、“始终打开”（以后都打开这个 App）或“不打开”。网站问过一次之后，它的“网站设置”里的“权限”和“设置 › 隐私”里就会多出“打开 App”一行，可选“询问”“允许”和“阻止”，选“阻止”后这个网站就打不开任何 App。你自己键入或打开的地址仍然会直接打开对应的 App。感谢 [Lakeland97](https://github.com/Lakeland97)。([#192](https://github.com/ZigaoWang/zigzag/issues/192))
- “设置 › 扩展”里的“从文件夹安装…”可以从 Mac 上的文件夹安装 Chrome 扩展。它取代了以前只在开发者模式下才出现的“加载已解压的扩展…”。([#194](https://github.com/ZigaoWang/zigzag/issues/194))
- “设置 › 扩展”会找出 Mac 上 App 里自带的 Chrome 扩展，比如从 App Store 下载的 StopTheMadness Pro，列在“来自这台 Mac 上的 App”下面，带一个“安装”按钮。扩展直接从 App 里读取，不会被改动，所以 App 更新时扩展也跟着更新。感谢 [Lakeland97](https://github.com/Lakeland97)。([#194](https://github.com/ZigaoWang/zigzag/issues/194))
- “设置 › 隐私”的网站列表里，每个网站下面会列出它的权限，和它的“网站设置”一样可选“询问”“允许”和“阻止”，不用打开网站就能修改或收回权限。感谢 [Lakeland97](https://github.com/Lakeland97)。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- “设置 › 通用”里每个已安装应用的那一行，以及应用自己的“文件”菜单里，都有“在‘访达’中显示”，会在它所在的文件夹里选中这个应用。感谢 [Lakeland97](https://github.com/Lakeland97)。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 把链接、地址或一段文字拖到地址上（边栏里、页面上方的栏里、分屏页面的顶条或 Zigzag Mini 都行）：链接或地址会在那里打开，其他文字会用你的搜索引擎搜索。地址周围会出现一圈描边，提示会落在哪里。感谢 [Lakeland97](https://github.com/Lakeland97)。([#182](https://github.com/ZigaoWang/zigzag/issues/182))
- “设置 › 外观”里的“边栏大小”可以把边栏设为小、中、大，就像 macOS 自己的边栏图标大小一样：标签页、文件夹、空间名称、收藏和地址一起放大或缩小，文字、图标和每一行都跟着变，选了马上生效。“中”就是一直以来的大小。感谢 [rocavence](https://github.com/rocavence)。([#183](https://github.com/ZigaoWang/zigzag/issues/183))
- 新标签页可以开在同一网站已有的标签页旁边：在“设置 › 标签页”里把“新标签页位置”设为“在同一网站的标签页旁边”。链接、从命令栏打开的页面或其他 App 打开的链接，会排在这个网站最后一个标签页后面；如果那个标签页嵌套在别的标签页下面，就放进同一组。还没有打开过的网站，页面会放在你之前选的位置。感谢 [bkonia](https://github.com/bkonia)。([#188](https://github.com/ZigaoWang/zigzag/issues/188))
- 开发者模式，和 Arc 一样，给你正在做的网站用。在任一网站的“网站设置”的 ⋯ 菜单或命令栏里选“开启开发者模式”，或者选“显示 › 开发者 › 为此网站开启开发者模式”（⌥⇧⌘D）。马上生效，并弹出提示，可以撤销。`localhost` 和 `127.0.0.1` 默认就在开发者模式中，“设置 › 开发者”会列出所有处于开发者模式的网站。处于开发者模式的标签页在边栏里的图标角上有一个小锤子，颜色跟着空间走，收藏的图标也有；指针移到上面会显示网站。页面上方的栏会用等宽字体显示完整地址，还有“拷贝链接”，以及分组排列的工具：带错误计数的 JavaScript 控制台、检查元素、网页的外观和尺寸，以及忽略缓存重新载入、清除网站缓存或 Cookie 后重新载入。在分屏浏览中，或关闭“在页面上方显示工具”时，这些工具在网站设置里；所有工具也都在“显示 › 开发者”和命令栏里。无痕浏览窗口不能开关开发者模式。在“设置 › 开发者”里关掉开发者模式，这些就都不会出现。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- “网页尺寸”可以让开发者模式中的页面变成真实设备的尺寸（iPhone、Pixel、Galaxy、iPad）、笔记本或台式机的窗口尺寸，或者你自己定的尺寸，横竖都行。这些尺寸在页面上方的栏里、“显示 › 开发者 › 网页尺寸”里，也可以在命令栏里按名称找到；“切换网页尺寸”（⌥⇧⌘M）会在页面上次用的尺寸和填满窗口之间切换。页面放在一块背景上，画出边缘，按钮旁边显示尺寸：名称，以及可以点按并键入的宽和高，按 ↑ 和 ↓ 每次调 1 点（按住 ⇧ 每次调 10 点）。网页检查器会停靠在它旁边。拖动右边、底边或角上的把手可以改成别的尺寸。比窗口还大的尺寸会按那个尺寸排版，再整体缩小显示，按钮旁边会写出缩放比例（“1920 × 1080，缩放至 54%”）。在“设置 › 开发者”里可以添加你自己的尺寸。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- “网页外观”可以让开发者模式中的页面显示浅色或深色外观，不管 Mac 当前是哪种；“显示打印样式”会按打印时的样子排版。⋯ 下面还有：停用 JavaScript、给每个元素加轮廓、用户代理（iPhone 或 iPad 上的 Safari、Chrome 或 Firefox，只发给处于开发者模式的网站）、用其他浏览器打开（“打开方式”），以及“在手机上打开”，也就是页面在局域网上的地址的二维码，其中的 localhost 会换成这台 Mac 在局域网上的地址。每个选择只对那个标签页有效，标签页转到别的网站时暂时搁置，关闭标签页后就没了。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- “设置 › 开发者”里的“信任这台 Mac 上服务器的证书”默认关闭，打开后，这台 Mac 上使用自签证书的 https 开发服务器会直接打开，不再弹出警告，信任的是它第一次出示的证书。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- 空间编辑器里“效果”旁边，以及空间的右键菜单里，有“使用默认颜色”，可以把空间恢复成创建时的颜色，重新跟随 Mac 的浅色和深色，去掉渐变、透明和颗粒。颜色改过之后才会出现，按 ⌘Z 可以撤销。感谢 [Lakeland97](https://github.com/Lakeland97)。([#190](https://github.com/ZigaoWang/zigzag/issues/190))
- 分屏浏览最多可以放四个标签页。把标签页拖到页面上：拖到边上占一半，拖到角上占四分之一，会有一个带小标签的预览显示它会落在哪里。三个标签页是一半加两个四分之一，四个是田字格；中间的分隔线可以拖动，整组在边栏里只占一行，重启后也会恢复。感谢 [Lakeland97](https://github.com/Lakeland97)。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 在分屏浏览中，拖动页面的顶条可以移动它：拖到另一个页面上，两个互换位置；拖到页面的边或角上，它就占那一半或四分之一；拖到边栏的标签页里，它就离开分屏，变成单独的标签页；拖出窗口，就在新窗口里打开（按住 Option 则在 Zigzag Mini 中打开）。按 Esc 取消，按 ⌘Z 放回原处。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- “放大窗格”可以把分屏中的一个页面临时放大，盖在其他页面上，什么都不会移动：按住 ⇧ 点按边栏那一行里它的部分，或者用它顶条上的按钮，或者按 ⇧⌘↩。点按旁边、按 Esc 或再放大一次，就会恢复。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 分屏浏览中每个页面都有自己的网站设置，从它顶条里地址末尾的按钮打开，顶条太窄时在它的 ⋯ 里。边栏地址旁边的网站设置按钮对应你当前所在的页面。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 分屏在边栏里的那一行会均匀显示三四个图标，指向某个图标会显示它的页面名称，连按两下可以给你点的那个页面重新命名。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- “文件”菜单和网站设置的 ⋯ 菜单里的“安装为应用”，可以把网站变成“应用程序”文件夹里的一个独立应用，在程序坞和 ⌘Tab 里有自己的图标。它会马上在自己的窗口里打开，登录状态和你在 Zigzag 里一样，指向其他网站的链接会在 Zigzag 中打开。“设置 › 通用”会列出你的应用，可以在那里移除。感谢 [Lakeland97](https://github.com/Lakeland97)。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 已安装应用的工具栏会用网站自己的颜色，就像 Chrome 和 Safari 里的网页应用一样，中间显示应用名称。可以只隐藏工具栏、只留下页面，窗口按钮浮在页面上：用“显示 › 隐藏工具栏”，或者右键点按工具栏，或者在“设置 › 通用”里关掉这个应用的“工具栏”开关。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 已安装应用的窗口在最前面时，会有它自己的菜单：“隐藏”和“退出”用的是它的名字，⌘Q 只退出这个应用，浏览器的“新建标签页”等菜单项不会出现。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 边栏可以放在右边：在“设置 › 外观”里打开“边栏放在右侧”，或者选“显示 › 将边栏移到右侧”。页面移到左边，窗口按钮留在左上角，面板和小播放器也跟着调整，隐藏的边栏会从右边缘滑出。“显示边栏”按钮移到页面上方那一栏的右端，不管边栏显示还是隐藏，它都待在同一个位置。感谢 [Lakeland97](https://github.com/Lakeland97)。([#166](https://github.com/ZigaoWang/zigzag/issues/166))
- 深色网页改用 [Dark Reader](https://darkreader.org) 的引擎来绘制，带着它对几千个网站的修正。网站自己的颜色会被逐一调暗，而不是先用滤镜把整个页面反色、再事后修补，所以用新式颜色写的网站（比如 Cloudflare 的控制台）不会再大半还是浅色。感谢 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 网站设置里的“强制深色”会把网站画成深色，哪怕它看起来已经是深色的，适合那些有部分区域仍然是浅色的网站。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 广告拦截也用上了 uBlock Origin 的过滤列表，由 Ghostery 的开源广告拦截引擎来匹配。Zigzag 会自己下载这些列表并保持更新，所以 YouTube 等经常改广告投放方式的网站，不用等 Zigzag 更新也能正常用。在 YouTube 上，它们取代了 Zigzag 自己的脚本，那个脚本有时会让视频停在“Something went wrong. Please try again later.”。([#129](https://github.com/ZigaoWang/zigzag/issues/129))
- Cookie 弹窗会自动帮你拒绝：网站的同意弹窗要求的 Cookie，Zigzag 会替你拒绝，只需要隐藏的弹窗就直接隐藏，从来不会替你同意。它认得 OneTrust、Cookiebot、Didomi、Sourcepoint 等一千多种弹窗，用的是 DuckDuckGo 的 [Autoconsent](https://github.com/duckduckgo/autoconsent)，和 DuckDuckGo 浏览器用的是同一套规则。想自己处理的话，在“设置 › 隐私”里把“Cookie 弹窗”设为“不处理”；也可以在某个网站的网站设置里单独开关，拒绝过之后那里会显示“已在此网站上拒绝”。感谢 [Lakeland97](https://github.com/Lakeland97)。([#175](https://github.com/ZigaoWang/zigzag/issues/175))
- “网站设置”重新做了。第一页显示网站、快捷操作、当前页面的开关，以及“连接”“权限”“扩展”各一行，一眼就能看到概况（“安全”“已允许 2 项”）。每一行点进去都是同一个面板里的单独一页，可以返回。缩放是“− 100% +”，点按百分比就会把页面恢复到 100%。感谢 [Lakeland97](https://github.com/Lakeland97)。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- 网站设置里的“连接”会显示网站的证书链，从网站一直到根证书：每张证书颁发给谁、由谁颁发、有效期、密钥和 SHA-256 指纹，以及 macOS 是否信任它。普通的 http 页面只会显示“不安全”。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- 网站设置里的“权限”会列出网站请求过的摄像头和麦克风、位置、通知和弹出式窗口，每项都可以设为“询问”“允许”或“阻止”。被阻止的弹出式窗口会直接拦下，不再提示；“重置权限”会忘掉你给这个网站的所有回答。“扩展”会列出你的扩展、每个扩展是否在这个网站上运行，以及“管理扩展”。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- Zigzag Mini 的顶栏会用页面的颜色，和已安装应用的工具栏一样，所以深色网站上面不会顶着一条浅色的栏，页面也和它严丝合缝地接在一起。
- 小播放器可以离开窗口：把它拖到屏幕上任何地方，盖在其他 App 上面也行，它会在每个空间里都保持在最上面，就像画中画一样。在窗口外松手，它会停到最近的屏幕角落；在窗口上松手，就和以前一样停在页面的角落。感谢 [Lakeland97](https://github.com/Lakeland97)。([#172](https://github.com/ZigaoWang/zigzag/issues/172))
- 视频全屏时可以只填满它所在的页面，边栏和窗口的其他部分都还在：在“设置 › 标签页”里把“全屏幕视频填满”设为“网页”，或者在某个网站的网站设置里打开“全屏幕只填满网页”，比如只给 YouTube 用。在分屏浏览中，视频只填满它自己那一块。按 Esc 或播放器自己的按钮可以退出。感谢 [Lakeland97](https://github.com/Lakeland97)。([#168](https://github.com/ZigaoWang/zigzag/issues/168))
- 标签页在窗口之间移动时保持原样，不会重新载入：把标签页拖到另一个窗口的边栏里（会有一条线显示落点），或者拖到它的页面上。在 Zigzag 外面松手，它就在自己的新窗口里打开。窗口里没有标签页了就会关闭，和 Chrome 一样，按 ⌘Z 可以把标签页找回来。感谢 [Lakeland97](https://github.com/Lakeland97)。([#167](https://github.com/ZigaoWang/zigzag/issues/167))
- 标签页右键菜单里的“在 Zigzag Mini 中打开”，会把页面原样移到 Zigzag Mini 窗口里，连历史记录一起，按 ⌘Z 可以把标签页放回去。把标签页拖出窗口时按住 Option 也一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#164](https://github.com/ZigaoWang/zigzag/issues/164))
- 给空间、文件夹或标签页选图标时，可以在图标网格下面的输入框里键入“cat”或“rocket”这样的名称，找到对应的表情符号。点按一个或按 Return 选中，按 Esc 回到图标。以前键入的字母会消失。感谢 [thekevinbrown](https://github.com/thekevinbrown)。([#163](https://github.com/ZigaoWang/zigzag/issues/163))
- 用鼠标中键点按地址可以关闭当前标签页，和中键点按边栏里它那一行一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#171](https://github.com/ZigaoWang/zigzag/issues/171))
- 休眠标签页的预览会说明它为什么休眠、大约释放了多少内存，比如“为省内存已休眠，释放了约 180 MB。”。它的图标外面换成了一圈均匀的细虚线，不再是粗点。([#140](https://github.com/ZigaoWang/zigzag/issues/140))
- “Zigzag 已更新”的提示 15 秒后会自己消失，和通知一样，鼠标指针停在上面时不会消失。“新功能”仍然在“帮助”菜单里。
- “更改图标”里的第一个选项显示网站自己的图标，一看就知道它是用来恢复网站图标的。

### 修复
- 打开过 Tampermonkey 的弹出窗口后，Tampermonkey 又能正常用了。之前弹出窗口会断开脚本和它之间的每个连接，脚本就每秒几百次地重新连接，菜单命令也不显示。
- 分屏浏览时，如果地址栏在页面上方、并且关闭了“无边框页面”，每个页面和它的按钮、地址条现在是一整张卡片，用页面自己的颜色，不再像一条浮在窗口上的横条。按钮离卡片的圆角远了一点，地址栏也会填满按钮之间的空间。
- PDF 阅读器的深色页面会保留图片原本的样子，照片不会再变成底片。文字和线条照样变深，扫描的页面也一样。([#226](https://github.com/ZigaoWang/zigzag/issues/226))
- 网页想打开 App 时的询问，会出现在 Zigzag Mini 或已安装 App 的窗口里、它自己的网页上方。以前会出现在后面的浏览器窗口里，所以在 Zigzag Mini 里点 claude.ai 的“Open Claude”好像没反应。
- 指针移到窗口边缘时，隐藏的边栏会更快出来；窗口旁边有另一块屏幕、指针稍微冲到那块屏幕上时也一样。([#206](https://github.com/ZigaoWang/zigzag/issues/206))
- 隐藏的边栏滑出或收回时不再闪：以前它可能先在要去的位置（出来或消失）显示一帧，再滑过去，看起来像是打开、关上又打开。([#206](https://github.com/ZigaoWang/zigzag/issues/206))
- 网页上打开 App 的按钮（比如 claude.ai 登录后的“Open Claude”）在你点按时总会询问，即使网页刚才的询问被搁置了。
- 网页应用会比 Zigzag 的菜单先收到自己的快捷键，和 Safari、Chrome 一样：Google 文档里的 ⌘A、⌘B，Slack、Linear、Notion 里的 ⌘K，用 ⌘[ 缩进等等。只有浏览器自己的快捷键（新标签页、重新打开关闭的标签页、窗口、地址栏、重新载入、空间、退出）无论网页想不想要都归 Zigzag；你在“设置 › 快捷键”里改过的快捷键，换了按键也照样归浏览器。([#219](https://github.com/ZigaoWang/zigzag/issues/219))
- 网页自己的“打印”按钮能用了，和 Safari 一样：成绩单或收据页上的“打印”会像 ⌘P 一样在窗口上弹出打印面板，网页会等你打印完或取消。
- Zigzag Mini 也有了“网站设置”，和浏览器窗口地址栏旁的是同一个按钮，在顶栏右侧“保持置顶”之前。不用先在浏览器窗口里打开页面，就能为网站打开或关闭深色网页，调整缩放、广告拦截或权限，以及清除网站数据。感谢 [Lakeland97](https://github.com/Lakeland97)。([#225](https://github.com/ZigaoWang/zigzag/issues/225))
- “网站设置”的“证书”页内容比窗口高时可以滚动，返回按钮和标题留在顶部；在证书链里选另一张证书时，它的详细信息不会再被面板底边截掉。([#220](https://github.com/ZigaoWang/zigzag/issues/220))
- 窗口旁边是桌面或另一台显示器时，快速把指针移到窗口边缘，隐藏的边栏也会一次滑出来。以前指针可能冲出边缘太远，边栏还没等你的手移回来就缩回去了，或者冲得太快窗口根本没注意到；现在指针有一点时间移回来，边栏会一直留着。([#206](https://github.com/ZigaoWang/zigzag/issues/206))
- 动画用同一套节奏：按下和悬停大约十分之一秒就有反应，开关这类小变化稍长一点，面板和菜单从打开它们的地方长出来、走得比来得快，边栏、提示和窗口布局都沿同一条曲线滑动。切换空间时，窗口的颜色、渐变和颗粒一起淡变，开关的圆钮和颜色同步移动，什么都不会弹跳。打开“减弱动态效果”时，什么都不会移动：要么淡入淡出，要么直接变过去。([#217](https://github.com/ZigaoWang/zigzag/issues/217))
- 根据一份私下报告做的安全修复：网站的图片和 PDF 都放在沙盒里的小程序中读取；用户脚本和安装它们的扩展分开运行；广告拦截只运行这个版本认可的脚本；网页不能不经询问就打开其他 App；点了“仍然访问”的证书会显示为不安全；停止会真正切断 AI App；扩展包和权限检查得更严格。
- 在“网站设置”和 Zigzag 其他面板上的点按、滚动和指针都只作用于面板本身：它下面的标签页不会再亮起，横向滚动不会再在背后切换空间，按住面板也不会拖动窗口。([#216](https://github.com/ZigaoWang/zigzag/issues/216))
- “网站设置”里的行（比如证书链里的）之间留出了一点空隙，选中的行和指针所在的行不再连在一起。
- 从 Arc 导入时只带来你选的部分：“空间和固定标签页”“书签”和“打开的标签页”各管各的；只导入打开的标签页时，它们会放进同名的空间，没有同名的就放进当前空间；你在 Arc 里关掉的标签页不会再回来。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 每个标签页各自翻译，“速览”里也一样：在另一个标签页开始翻译，不会再让前一个停下；翻译的提示只在你看着那个网页时显示；翻译不了的网页会恢复原文，不会停在翻了一半的样子。([#218](https://github.com/ZigaoWang/zigzag/issues/218))
- 扩展给标签页发消息时，会拿到第一个回答，不会因为网页上有个只听不答的用户脚本而一直等下去。
- 网页会议里共享屏幕时，现在可以只共享一个窗口，而不只是整个屏幕。网站请求共享你的屏幕时，Zigzag 会像 Safari 一样提供“共享窗口…”和“共享屏幕…”，选了哪个，就会出现 macOS 对应的选取器。([#211](https://github.com/ZigaoWang/zigzag/issues/211))
- 画中画的视频在你切换到别的 App 或别的桌面时会一直留在屏幕上，像在 Safari 里一样浮在所有窗口上面，直到你关掉它。以前它会被下一个 App 挡住，也只留在开始播放的那个桌面上。感谢 [alextend](https://github.com/alextend)。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 没有标签页的空间会显示一张空的页面卡片，带阴影，颜色也和边栏不同，不再是边栏的颜色铺满整个窗口。感谢 [alextend](https://github.com/alextend)。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 这台 Mac 上没有其他浏览器时，导入窗口会显示“在这台 Mac 上没有找到其他浏览器”，并提供“选取文件…”，用来导入密码 .csv 文件或 Safari 的导出文件。以前它的选项会全部堆在窗口左上角。([#212](https://github.com/ZigaoWang/zigzag/issues/212))
- 分屏浏览的每个页面四个角都是同样的圆角，不管挨着窗口的哪条边、页面之间的空隙还是上方的工具栏：左右排、上下排、三个或四个页面，边栏在左边或右边，全屏时也一样。以前挨着窗口边缘的角是方的，全屏时和其他角对不上。 ([#203](https://github.com/ZigaoWang/zigzag/issues/203))
- 边栏里分屏浏览的那一行和周围的标签页对齐了：每个页面的图标都在标签页图标的位置上，第一个正好在上面那些图标的正下方，有空间时显示标题，你所在的那一行里当前页面会亮起来。已固定列表和文件夹里也一样，边栏的每种大小都是如此。 ([#203](https://github.com/ZigaoWang/zigzag/issues/203))
- 三个或四个页面的分屏浏览现在可以像两个页面的一样固定、加入收藏和放进文件夹：在边栏里是一行，在收藏里是一个方块，每个页面一个小图标，按页面的位置排好。点开后所有页面按原来的布局打开，重启后还在，取消固定或拖回“标签页”时也保持原样。以前固定时只会固定其中一个页面，其余的留在原处，按 ⌘Z 后还会少一个页面；现在按一次 ⌘Z 就能把每个页面放回原位。在固定分屏的那一行里双击某个页面，可以给这个页面改名。 ([#203](https://github.com/ZigaoWang/zigzag/issues/203))
- “网站存储的数据”下的“全部显示”现在一点就开，网站再多列表也能流畅滚动。以前所有网站的行会一次全部生成，点按时会卡一下，滚动也很慢。 ([#207](https://github.com/ZigaoWang/zigzag/issues/207))
- 中语智汇（web.zyamoy.com）和其他启动时要用 FingerprintJS 2 的网站能正常打开了，不会再一片空白。广告和跟踪器拦截会拦下这个库，这些网站少了它就停住了；现在会给它们一个无害的替身，不会透露你 Mac 的任何信息。 ([#202](https://github.com/ZigaoWang/zigzag/issues/202))
- DeepSeek 不会再提示你检查浏览器插件了。广告和跟踪器拦截会拦下它的遥测请求，它以为是广告拦截插件在捣乱；现在被拦下的遥测会在页面里直接得到一个空回应，什么都不会发出去，网站照常使用。 ([#208](https://github.com/ZigaoWang/zigzag/issues/208))
- 退出再重新打开 Zigzag 后恢复的标签页，在真正载入之前不会再看起来像已经载入了。页面没在运行的标签页，不管是怎么变成这样的，现在看起来都一样：在标签页列表里，图标周围有一圈和休眠标签页一样的细虚线；固定的页面和收藏只在页面真正载入时才有那圈细边。把指针移到上面，预览卡片会说明原因：为省内存已休眠，或者 Zigzag 重新打开后还没有载入。和以前一样，点按就会载入。 ([#205](https://github.com/ZigaoWang/zigzag/issues/205))
- 页面进入全屏时顶部不会再先出现一条白边，进入全屏时会测量自身大小的网站能拿到正确的尺寸。
- 设置 › 扩展里会直接写出扩展哪些功能用不了，比如“侧边栏和通知在 Zigzag 里用不了。”，不再只写“2 个功能用不了”，把名字藏在提示里。
- 隐藏的边栏不管你把指针移到窗口边缘有多快，滑出来的样子都一样了。以前快速移过去时，指针可能冲出边缘，边栏会滑出、缩回、再滑出；现在快速移动也算是想打开它，边栏会像慢慢移过去时一样，一次顺畅地滑出来。只是路过边缘时，边栏仍然保持隐藏。 ([#206](https://github.com/ZigaoWang/zigzag/issues/206))
- 深色网页能察觉网站自己切换主题了。一开始是深色、后来用网站自己的主题菜单换成浅色的网站，会被画成深色；换成深色的网站会保持原样，不用重新载入。感谢 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 网页载入后换了颜色时，比如深色的应用画在白色页面上，或者网站切换了主题，页面上方的栏、分屏浏览的标题栏和 Zigzag Mini 的顶栏也会跟着变，不会一直是白色。感谢 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- YouTube Music 在你没在看的标签页里也会接着播下一首了。以前每首歌放完就卡在加载，要暂停再播放才继续：窗口外的网页加载不了下一首，所以正在播放声音的标签页现在会留在窗口里（看不见），小播放器在两首歌之间消失时也会把网页留在窗口里。感谢 [Lakeland97](https://github.com/Lakeland97)。([#199](https://github.com/ZigaoWang/zigzag/issues/199))
- 在“设置 › 通用”里点“设为默认”后，macOS 一确认按钮就会更新，不用再点第二次。感谢 [ze-mu-zhou](https://github.com/ze-mu-zhou)。([#195](https://github.com/ZigaoWang/zigzag/issues/195))
- “翻译”会翻译网页里所有不是你的语言的内容，不再只翻译整页都是别的语言的网页。英文网页里的一段中文或一句日文引语会单独翻译，中文网页里的英文代码保持原样。只有整页都已是你的语言时，才会提示“此页面已是”你的语言。在同一个窗口里再翻译一个同语言的网页，或者从已翻译的网页前往另一个网页后再翻译，也都可以了。感谢 [Lakeland97](https://github.com/Lakeland97)。([#197](https://github.com/ZigaoWang/zigzag/issues/197))
- 隐藏的边栏滑出和收回更顺滑了，全屏时也一样。
- 滑出来的边栏和固定显示的边栏颜色一致了，不会再偏灰。
- Motrix 扩展可以和 Motrix App 配对了。之前点“配对”还没连到 App 就提示连接失败：扩展认不出 Zigzag 给它自己文件的地址，现在只在需要的那一项检查里给它 Chrome 的地址。
- Tampermonkey BETA 和正式版 Tampermonkey 一样能用了。以前它一启动就停住，弹出窗口打不开，脚本也不会运行；现在它能正常启动，打开脚本的 .user.js 地址会出现它的安装页，装好的脚本也会运行，不允许内联脚本的网站上也一样。 ([#200](https://github.com/ZigaoWang/zigzag/issues/200))
- 边栏在右边、地址栏在边栏里时，页面会一直延伸到窗口顶部，和边栏在左边时一样，上面不再多出一条。窗口按钮在边栏顶部那一行的开头，接着是边栏按钮，后退、前进和重新载入在那一行的末尾，和边栏在左边时同一行。地址栏在页面上方时，它们留在那一栏的开头。([#166](https://github.com/ZigaoWang/zigzag/issues/166))
- 安装没有后台页面的扩展（比如一些只修改页面的扩展）不会再让 Zigzag 退出。([#194](https://github.com/ZigaoWang/zigzag/issues/194))
- 设置开着时切换“无边框页面”，设置不会再保持原来的大小排版：分区列表旁边不再多一条滚动条、下面不再有一条白边，开关也和搜索栏对齐了。现在设置会随着页面留出或收回边距一起移动，页面的圆角和阴影也跟着移动，不再直接跳到最终位置。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#184](https://github.com/ZigaoWang/zigzag/issues/184))
- 设为“询问”的权限每次都会询问，和 Safari 一样：你对网站摄像头、麦克风、位置或通知请求的回答只对当前页面有效，下次访问时网站会再问一次。“允许”和“阻止”会保留，可以在网站设置、“设置 › 隐私”，或者地址栏的摄像头按钮里用“在此网站上始终允许”来设。感谢 [Lakeland97](https://github.com/Lakeland97)。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- 页面内查找的计数和它实际逐个经过的匹配完全一致，和 Safari 一样：隐藏的文字、脚本和跨两个段落的词不再计入，框架里的匹配会计入。页面载入完成后会重新计数。感谢 [Lakeland97](https://github.com/Lakeland97)。([#180](https://github.com/ZigaoWang/zigzag/issues/180))
- 分屏中被放大的页面，在页面互换、移动或改变布局时会回到原位，和有页面加入或离开时一样。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 地址栏在页面上方、分屏上下排列时，放大上面的页面不会再让那一栏自己的按钮和地址又出现在旁边。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 小播放器的窗口在另一个空间时，它会去屏幕的角落，而不是一个你看不见的窗口的角落；在那个窗口原本所在的位置松手，也不会再吸附过去。小播放器拿着键盘焦点时关闭窗口，不会再让那个窗口闪到前面一下。([#172](https://github.com/ZigaoWang/zigzag/issues/172))
- 速览的周围会用页面自己的颜色，和分屏浏览的页面一样，所以深色页面的顶部不会再有一条浅色的条。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 扩展在页面右键菜单里的项目只出现一次，不会重复两次（比如 Bitwarden 的）。感谢 [rocavence](https://github.com/rocavence)。([#186](https://github.com/ZigaoWang/zigzag/issues/186))
- 重启安装更新后，之前打开的一切都会恢复，包括 Zigzag Mini 窗口；你的窗口、空间、标签页和分屏会在更新重启 Zigzag 的那一刻存储下来。
- 关掉深色网页时，本身就是深色的网站，它上方的栏、Zigzag Mini 的顶栏和已安装应用的工具栏也会恢复成深色，而不是白色。感谢 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 边栏在右边、地址栏在标签页旁边时，页面上方那一条不再只孤零零地放着窗口按钮：后退、前进和重新载入紧跟在后面，和页面上方的栏一样。感谢 [Lakeland97](https://github.com/Lakeland97)。([#181](https://github.com/ZigaoWang/zigzag/issues/181))
- 网站设置里很长的网站名称不会再丢掉开头（“…mini.google.com”）：它会稍微缩小以完整显示，子域名比表明网站归属的域名颜色更淡；只有还是放不下时，才会省掉整段子域名，域名本身永远不省。完整名称在工具提示里，VoiceOver 也会读出。速览、Zigzag Mini、分屏页面的顶条和已安装应用的栏也会完整保留网站的域名，被截短的长个人资料名称在指针悬停时会完整显示。感谢 [Lakeland97](https://github.com/Lakeland97)。([#189](https://github.com/ZigaoWang/zigzag/issues/189))
- 地址在页面上方时，分屏浏览中被放大的窗格会把它的顶条（地址和按钮）一起带到上面，不再把顶条留在那一栏里。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 从分屏浏览的窗格打开的网站设置，会在窗格移动时关闭（比如分屏结束、窗格被放大或两个窗格互换），不再停留在窗格顶条原来的位置。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 一个窗口里开着网站设置或下载时，在另一个窗口里点按同一个按钮，第一次点按就会在那里打开，而不只是关掉另一个窗口里的。链接预览和阅读器里的 Esc 也不会再等另一个窗口里开着的面板。
- 已安装应用的窗口刚关闭后，从程序坞或“访达”再次打开它，会打开它的窗口，不会只剩下一个没有窗口的程序坞图标。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 在分屏浏览中把固定页面的窗格拖出窗口，不会再打开一个空窗口并卸载那个固定页面。固定页面属于每个窗口，所以它会留在原处。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 在“显示所有标签页”中，固定页面和标签页组成的分屏，卡片上会显示两个页面，各在自己那一边；你在固定页面上时，选中的也是这张卡片。以前只显示标签页。
- 开着扩展浏览一段时间后，后退、前进或点按链接不会再让 Zigzag 崩溃。以前每换一次网站，扩展的脚本就可能多出一份副本，多到最后没法交给新页面。感谢 [Lakeland97](https://github.com/Lakeland97)。([#178](https://github.com/ZigaoWang/zigzag/issues/178))
- 打开深色网页时，自带深色外观的网站（比如 GitHub 或 YouTube Music）会完全保持原样，哪怕页面上内容很少，也不会被涂成半浅半深。第一次访问或重启后，它不会再在深色主题出现前闪白一下，上方的栏也是深色的。Zigzag 会按个人资料记住哪些网站是深色的，清除网站数据或历史记录时一并忘掉。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 在分屏浏览中，鼠标的后退和前进按钮以及轻扫手势，会作用于指针下面的页面，并让它成为当前页面，而不是作用于你上一次所在的页面。感谢 [Lakeland97](https://github.com/Lakeland97)。([#170](https://github.com/ZigaoWang/zigzag/issues/170))
- 分屏浏览中每个页面上方的顶条在深色页面上也看得清：地址和按钮会变成浅色，和页面上方的栏一样。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 边栏隐藏时，指针只是路过窗口边缘、要去别处（比如那一边的另一台显示器），不会再把边栏拉出来停在那里。指针停在边缘或刚越过边缘时边栏才会打开，指针离远了才会收起。编辑地址时、网站设置或下载开着时，或者命令栏开着时，边栏也不会再从下面滑进来。感谢 [vandenbulckjean](https://github.com/vandenbulckjean) 的修复。([#176](https://github.com/ZigaoWang/zigzag/issues/176))
- “显示所有标签页”打开时很流畅，第一次也是，关闭并切到另一个标签页时也不会卡一下。
- 速览的顶条和分屏浏览的一样细，边框也更细，页面能用的空间更大。速览里的页面保留各自的滚动条，和 Safari 一样，不再给每个页面都加上一条一直显示的滚动条。
- 页面顶部的提示消失时会滑回上面，和出现时的方向一样，而不是突然消失。带按钮的提示（比如“撤销”或“固定此页面”）有关闭按钮，关闭固定标签页后的提示也更短了。
- 窗口比较矮时，设置里的分区列表可以滚动，不会超出底部。感谢 [Lakeland97](https://github.com/Lakeland97)。([#169](https://github.com/ZigaoWang/zigzag/issues/169))
- 在“设置 › 隐私”里，开关“拦截广告和跟踪器”时，开关会一直留在右边缘。
- 扩展一打开就知道有哪些固定标签页和收藏，所以 1Password 的通行密钥等扩展功能在它们上面也能用，不会再报“Tab not found”。
- Cloudflare 的“确认你是真人”验证（Turnstile）不会再在每次续期时记录一条错误，比如在 linux.do 上。

## [0.8.6] - 2026-11-12

### 新功能
- 设置的各个分区归到了几个标题下：浏览器、工具、隐私与安全和高级。

### 修复
- 在 macOS 27 上，即使是 Dashlane 或 1Password 这样的密码管理器（而不是 Zigzag）负责填写，登录栏也会显示钥匙图标并打开 Mac 的自动填充面板，可以在那里选它的登录信息。([#57](https://github.com/ZigaoWang/zigzag/issues/57))
- ⌘Z 和 ⇧⌘Z 会先交给页面处理，所以 Google 表格这样的网页应用可以撤销它们自己的更改。页面不处理这个按键时，Zigzag 自己对边栏的撤销仍然有效。感谢 [Lakeland97](https://github.com/Lakeland97)。
- Google 表格打开后不会再过一会儿就变模糊：页面现在知道自己所在窗口的大小了。([#161](https://github.com/ZigaoWang/zigzag/issues/161))
- 打开深色网页时，新标签页和从休眠中唤醒的标签页不会再闪白，网站存储的深色配色会在第一帧就检查。感谢 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 载入进度条回到了页面顶部；0.8.5 把它画到了底部。
- 在“更改图标”里，再点按一次已选中的图标，或者删掉表情符号，就会恢复网站自己的图标。([#153](https://github.com/ZigaoWang/zigzag/issues/153))

## [0.8.5] - 2026-11-12

### 新功能
- 在“设置 › 自动化”里打开后，AI 应用可以通过 MCP 使用 Zigzag：列出、打开和读取你的标签页，截图，点按和键入。它只在这台 Mac 上可用，需要密钥，并且永远不会碰无痕浏览窗口、密码或 Zigzag 自己的页面。被 AI 应用使用的标签页会显示出来，并带有“停止”。“拷贝配置”和“拷贝提示词”让你粘贴一次就能连上一个应用。([#99](https://github.com/ZigaoWang/zigzag/issues/99))
- 设置分了组，“自动化”有了自己的面板。([#99](https://github.com/ZigaoWang/zigzag/issues/99))
- 可以给标签页、固定标签页或收藏换上自己的表情符号或符号：右键点按 › “更改图标…”，用“使用网站图标”换回来。([#153](https://github.com/ZigaoWang/zigzag/issues/153))
- 第一次访问之后，深色网页会用浅色网站自己配色的深色版本来绘制它，照片和颜色保持真实，页面从第一帧起就是深色的。对读不出配色的网站，仍然用原来的滤镜。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 深色网页对框架里的图片、Web 组件和背景处理得更好，还新增了纯黑背景选项。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 小播放器可以从任意边或角调整大小，会吸附到页面的角落（按住 ⌘ 可以放在任何位置），记住大小和位置，并支持空格键和 Esc。([#156](https://github.com/ZigaoWang/zigzag/issues/156))
- 在 Chrome 网上应用店里，商店自己的按钮会显示“添加到 Zigzag”，并通过 Zigzag 安装。感谢 [philigrin](https://github.com/philigrin) 找到了做法。([#130](https://github.com/ZigaoWang/zigzag/issues/130))
- 关闭一个折叠了嵌套标签页的标签页时，嵌套的标签页也会一起关闭，可以撤销。([#155](https://github.com/ZigaoWang/zigzag/issues/155))

### 修复
- 文件夹里的页面开着时，文件夹也能重新合上了。([#154](https://github.com/ZigaoWang/zigzag/issues/154))
- 小播放器只会跟随你正在看的视频，不会跟随你离开的页面上那种静音预览。([#156](https://github.com/ZigaoWang/zigzag/issues/156))
- 双指轻扫后退和前进的方向和你的 Mac 滚动方向一致，和 Safari 一样。感谢 [philigrin](https://github.com/philigrin)。([#147](https://github.com/ZigaoWang/zigzag/issues/147))
- 嵌入在页面中、来自你从没打开过的网站的内容也能拿到它的 Cookie，所以共享的聊天作品之类的嵌入内容能打开了。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#143](https://github.com/ZigaoWang/zigzag/issues/143))
- 停靠在侧边的网页检查器会留在它自己的标签页上，不会被地址栏挡住。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#148](https://github.com/ZigaoWang/zigzag/issues/148))
- 地址栏在页面上方时，显示和隐藏边栏的滑动很流畅，地址末尾也留有空间。感谢 [vandenbulckjean](https://github.com/vandenbulckjean)。([#151](https://github.com/ZigaoWang/zigzag/issues/151))
- 当你唯一的 Chrome 系浏览器是 Vivaldi、Arc 或某个测试版时，1Password 也能连上它的 Mac App。([#145](https://github.com/ZigaoWang/zigzag/issues/145))

## [0.8.4] - 2026-11-11

### 新功能
- “密码…”会在页面的输入栏旁直接打开 Mac 的自动填充面板，由 macOS 填写登录信息。它也在输入栏右键菜单的“自动填充”下，以及登录栏的钥匙图标上。([#132](https://github.com/ZigaoWang/zigzag/issues/132))
- YouTube 广告会被拦截，而且不会影响 YouTube 自己的对话框和滚动。如果你用了 uBlock Origin Lite 或 AdGuard 这样的广告拦截扩展，在 YouTube 上会交给它处理。([#129](https://github.com/ZigaoWang/zigzag/issues/129))
- 从有多份个人资料的 Chrome 或其他浏览器导入时，每份个人资料都会变成一个以它命名的空间。再次导入会加到同样的空间里。([#131](https://github.com/ZigaoWang/zigzag/issues/131))
- “帮助 › 键盘快捷键”会打开快捷键列表。([#122](https://github.com/ZigaoWang/zigzag/issues/122))
- 设置搜索可以用你习惯的说法找到启动、主页、深色模式和默认浏览器的设置。([#121](https://github.com/ZigaoWang/zigzag/issues/121))
- 被 Zigzag 休眠的标签页，图标外面会有一圈虚线，和 Chrome 一样，指针指向时会说明原因。([#140](https://github.com/ZigaoWang/zigzag/issues/140))

### 修复
- 后台标签页不会再因为耗电多而毫无预警地被休眠：Zigzag 会先提示它 2 分钟后休眠，并提供“保持唤醒”让它继续运行。安静的标签页也不会再替别的标签页背锅。([#140](https://github.com/ZigaoWang/zigzag/issues/140))
- Mac 上开着代理（比如 Clash）时，地址输错了会提示 Zigzag 打不开这个网站并指出是代理，而不是怪到网络头上。服务器返回空错误时会显示错误页面，而不是一片空白。([#137](https://github.com/ZigaoWang/zigzag/issues/137))
- 入门指南和 App 对上了：概览显示的是真实页面，指南留在窗口里面，每一步都会写出你设置的快捷键。([#133](https://github.com/ZigaoWang/zigzag/issues/133))
- 分屏中的固定页面在边栏里只显示为一行。([#114](https://github.com/ZigaoWang/zigzag/issues/114))
- 很窄的分屏窗格也会保留地址和关闭按钮。([#115](https://github.com/ZigaoWang/zigzag/issues/115))
- 开关打开时会填上你的强调色。([#116](https://github.com/ZigaoWang/zigzag/issues/116))
- 没有扩展时，网站设置会提供“获取扩展”。([#117](https://github.com/ZigaoWang/zigzag/issues/117))
- 中文里所有地方的 profile 都统一叫“个人资料”，翻译那一行会写出语言名称。([#118](https://github.com/ZigaoWang/zigzag/issues/118))
- “新建空间”在所有地方的写法都一样了。([#119](https://github.com/ZigaoWang/zigzag/issues/119))
- 历史记录在每一行只显示一次时间。([#120](https://github.com/ZigaoWang/zigzag/issues/120))
- 网站数据的标签去掉了一个多余的句号。([#122](https://github.com/ZigaoWang/zigzag/issues/122))
- 命令栏里“设置”只列出一次，各行也不会再用灰字重复自己的标题。([#135](https://github.com/ZigaoWang/zigzag/issues/135), [#136](https://github.com/ZigaoWang/zigzag/issues/136))
- Zigzag Mini 的最近列表不再列出载入失败的页面。([#136](https://github.com/ZigaoWang/zigzag/issues/136))

## [0.8.3] - 2026-11-11

### 新功能
- 边栏的 + 按钮，以及在边栏空白处右键点按，都会打开 Zigzag 自己的菜单：新建标签页、新建文件夹和新建空间…，带各自的快捷键。([#100](https://github.com/ZigaoWang/zigzag/issues/100))
- Zigzag 会跟随“增强对比度”和“降低透明度”：线条、边缘和浅色文字更明显，面板变成不透明。([#105](https://github.com/ZigaoWang/zigzag/issues/105))
- Claude 的侧边面板可以在 Zigzag 中打开了，可以登录并和它聊天。([#112](https://github.com/ZigaoWang/zigzag/issues/112))

### 修复
- 隐藏 YouTube 的广告拦截器警告后，页面可以重新滚动了。([#113](https://github.com/ZigaoWang/zigzag/issues/113))
- 最小化的小播放器会继续播放静音或无声的视频。([#111](https://github.com/ZigaoWang/zigzag/issues/111))
- ⌃Tab 切换器留在边栏旁边的页面上，标签页多时会分行排列。([#110](https://github.com/ZigaoWang/zigzag/issues/110))
- 网站设置不会再把某个操作单独留在一行，网站开关的间距也和 Zigzag 其他地方一致了。([#104](https://github.com/ZigaoWang/zigzag/issues/104))
- 设置里的删除按钮在指针指向某一行时出现，所有地方都一样。([#101](https://github.com/ZigaoWang/zigzag/issues/101))
- 有多份个人资料时，“设置 › 密码”读起来更清楚；窗口窄时，快捷键的提示会换行；中文里“填写”统一用一个词。([#106](https://github.com/ZigaoWang/zigzag/issues/106), [#107](https://github.com/ZigaoWang/zigzag/issues/107), [#108](https://github.com/ZigaoWang/zigzag/issues/108))
- 存储会话时会跳过没有任何变化的写入。([#89](https://github.com/ZigaoWang/zigzag/issues/89))

## [0.8.2] - 2026-11-11

### 修复
- 地址栏在页面上方时，分屏浏览只有一套控件：每个页面自己的栏会并入顶部那一行，不再重复显示后退、重新载入和地址。([#97](https://github.com/ZigaoWang/zigzag/issues/97))
- iCloud 密码等需要和 Mac 上某个 App 通信的扩展，在每份个人资料里都会保持连接，不会过几分钟就要你输入新的验证码。([#98](https://github.com/ZigaoWang/zigzag/issues/98))
- “密码…”会一直开着，直到你选了一个登录信息或去做别的事，不会一打开就关上。([#96](https://github.com/ZigaoWang/zigzag/issues/96))
- 你打开过的固定页面，即使所在的文件夹合上了，也会显示在文件夹下面，和 Arc 一样。([#94](https://github.com/ZigaoWang/zigzag/issues/94))
- 按住 ⌥⌘ 拖动可以从窗口的任何地方移动窗口，设置和空窗口也一样。([#95](https://github.com/ZigaoWang/zigzag/issues/95))
- Zigzag 启动快了一点，“帮助 › 报告问题”生成的卡顿报告会说明当时在运行什么。([#89](https://github.com/ZigaoWang/zigzag/issues/89))
