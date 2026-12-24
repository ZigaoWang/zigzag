<!--
繁體中文版版本說明。版本、日期、條目順序、問題連結和致謝名單請與 CHANGELOG.md 保持一致。
用語請參考 docs/i18n/glossaries/zh-Hant.md。翻譯不完整或尚未翻譯的版本，App 會顯示英文版說明。
-->
# 版本記錄

版本依發行時間由新到舊排列。Zigzag 會在 App 內顯示目前版本的說明；所有版本可見
[zigzagbrowser.com/release-notes](https://zigzagbrowser.com/release-notes)。

## [Unreleased]

### 新功能
- 在網頁連結上使用「查詢」（依 Mac 觸控式軌跡板設定，用力按一下或三指點一下），連結旁邊就會出現它的網頁預覽。按一下預覽即可在分頁中開啟。在「設定 › Zigzag Mini」中，「連結預覽」可以改為在頁面上的 Mini 或 Mini 視窗中顯示，「按一下預覽時」可以讓你直接在預覽裡操作網頁。選擇「關閉」則保留 Mac 內建的預覽。感謝 [ghostflyby](https://github.com/ghostflyby)。 ([#1047](https://github.com/ZigaoWang/zigzag/pull/1047))
- 「設定 › 側邊欄」新增「空間名稱」，和以前一樣預設開啟：關閉後，分頁上方的空間名稱會消失，分頁隨之上移。這時在側邊欄的空白處按右鍵，就能隱藏已固定分頁或為它們排序。 ([#1051](https://github.com/ZigaoWang/zigzag/issues/1051))

### 變更
- 在頁面內 Mini 的瀏覽記錄開頭回上一頁，現在會關閉這個 Mini，按住 ⇧ 按連結打開的 Mini 也一樣。上一頁按鈕、它的快速鍵和輕掃都可以。以前在這裡回上一頁沒有任何反應。感謝 [ghostflyby](https://github.com/ghostflyby)。 ([#1047](https://github.com/ZigaoWang/zigzag/pull/1047))
- 設定裡多了獨立的「側邊欄」部分，原本在「外觀」裡的側邊欄設定都在這裡；「外觀」則分成視窗、網址列和網站幾組。所有設定都還在，也保持你原本的選擇。 ([#1048](https://github.com/ZigaoWang/zigzag/issues/1048))
- 截圖時拖選區域，工具列會保持不動，放開後再平滑展開，露出「截圖」按鈕。以前一開始拖，它就會突然變寬。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 按住 ⇧ 固定網頁時，詢問固定到哪裡的面板現在以有標籤的「名稱」欄位開頭，資料夾和新資料夾的名稱在它下面對齊。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 新增空間規則時，規則涵蓋的範圍現在就寫在「符合」下面，按鈕也從「儲存」改成了「新增」。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在「設定 › 開發者」和「設定 › 翻譯」裡，現在按一下小小的 × 就能把網站、語言、網頁尺寸或伺服器從列表中移除，和設定裡的其他列表一樣。以前每一行都是一個更大的「移除」按鈕。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 設定裡「⌘ 點一下的連結放在來源分頁下」「網站下載檔案前先詢問」和「為這些網站保留 Cookie」下面的說明，現在直接說清楚每一項的作用。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在指令列裡輸入時，結果中已經開啟的分頁旁邊會顯示「切換到分頁」，和要新開啟的網頁一眼就能分清。標題較長時，也會用上短網址留下的空間。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 書籤頁面上的資料夾現在和設定裡的各個部分樣式一致，資料夾圖示也和書籤列裡的一樣。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 登入欄位下方的密碼選單裡，最底下開啟已儲存密碼的連結現在叫「管理密碼」。以前它叫「密碼」，和上面開啟 Mac 本身清單的「密碼…」幾乎一樣。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))

### 修正
- 點按從螢幕邊緣拉出的側邊欄旁的網頁後，把指標移開，網頁收起時瀏覽器視窗會留在原處，不再跑到最前。 ([#1015](https://github.com/ZigaoWang/zigzag/issues/1015))
- 迷你播放器自己消失，或被你關閉、縮到最小時，在其他桌面或 Dock 裡的 Zigzag 視窗會留在那裡，不再跟著冒出來。 ([#1033](https://github.com/ZigaoWang/zigzag/issues/1033))
- 很窄的 Zigzag Mini 工具列上現在一定會留出可以拖動視窗的空位，「在…中開啟」也不會再被擠成空白按鈕。放不下的按鈕會收進工具列末端的 ⋯ 選單。 ([#1045](https://github.com/ZigaoWang/zigzag/issues/1045))
- 「在 Zigzag Mini 中開啟區塊」現在會帶上所選部分在原頁面裡的背景，一出現就在正確的位置，調整視窗大小時也不再跳來跳去。 ([#1046](https://github.com/ZigaoWang/zigzag/issues/1046))
- 只有一個空間時，在側邊欄上左右滑動不會再讓它移動。無論側邊欄是展開、收合還是從螢幕邊緣出現，都保持不動。 ([#1052](https://github.com/ZigaoWang/zigzag/issues/1052))
- 回到休眠的分頁時，會先顯示清晰的網頁畫面，不再閃白，隨後網頁出現在你原來的位置，重新打開 Zigzag 後也一樣。如果你在網頁準備好之前捲動、點按或輸入，它會停在你移到的位置。 ([#1044](https://github.com/ZigaoWang/zigzag/issues/1044))
- 在書籤列檔案夾的選單裡用滑鼠中鍵點按網頁，現在會在目前分頁後面的新分頁中打開，和直接在書籤列上一樣。檔案夾裡的檔案夾和書籤列末端的 » 選單也是如此。 ([#1054](https://github.com/ZigaoWang/zigzag/issues/1054))
- 讓分頁休眠的擴充功能（如 New Tab Suspender）現在可以用了：分頁會真正休眠，擴充功能也能知道哪些分頁在休眠、每個分頁上次是什麼時候使用的。正在顯示、播放聲音、通話中或有你輸入內容的分頁會保持喚醒。Firefox 擴充功能還可以隨分頁儲存設定，New Tab Suspender 的開關需要這一點。獲准查看你造訪的網站的擴充功能，現在能得到每個分頁的網址和標題，和 Chrome、Firefox 一樣。 ([#1043](https://github.com/ZigaoWang/zigzag/issues/1043))
- 指標移到摺疊成圖示的側邊欄上時，分頁上方那條線的末端現在會顯示「清除」，和展開的側邊欄裡一樣。這條線也在上下圖示的正中間了。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 側邊欄摺疊成圖示時，點分頁上的 × 現在每次都能關閉，按多久都一樣。之前在展寬的側邊欄裡，按下時 × 可能會消失，分頁就關不掉。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 側邊欄摺疊成圖示時，指標停在第一個分頁上現在也會顯示網頁卡片，停在關著的檔案夾上會顯示裡面的內容。指標不動、連續關閉分頁時，移到指標下的分割顯示也有 × 了。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 在側邊欄裡用滑鼠中鍵點分頁的 × 或喇叭，現在會關閉分頁，和點這一列的其他地方一樣。之前沒有反應。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 側邊欄摺疊成圖示時，所有圖示大小一致，底部按鈕的間距和分頁一樣；收回去的時候，網址和細線也不會再跳一下。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 分割顯示時，點浮在頁面上方的側邊欄，不會再切到它下面的那個頁面。上一頁、重新載入和網址都作用於你所在的頁面。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 分割顯示時，抓住兩個頁面之間的分隔線不會再跳一下；按兩下讓兩邊等寬，指標稍微滑動也不會被取消。離開分割顯示後馬上回來，頁面上不會再留下一張空白卡片。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 側邊欄摺疊成圖示、網址列顯示在網頁上方時，視窗按鈕現在完整地待在網址列裡，不再壓在網頁的角上。設為「自動隱藏」時，它們會和網址列一起隱藏，不會再落到最前面的幾個圖示上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 把開著頁面的已固定分頁或收藏拖到另一個個人資料的視窗的側邊欄裡時，現在會先詢問，和拖分頁一樣，因為頁面會在那裡重新載入。以前已固定分頁不詢問就重新載入，填寫的內容會遺失；收藏則是選了「取消」，頁面仍留在另一個視窗裡。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 開著「結束前詢問」時，即使開啟了會監聽你離開頁面的網頁 App，按 ⌘Q 現在也會詢問。以前明明沒有頁面問過你，Zigzag 也可能直接結束。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Zigzag 正在問別的事（例如是否清除瀏覽記錄）時按 ⌘Q，現在會關掉那個提示，並在結束前詢問（開著「結束前詢問」或有檔案在下載時）。以前 Zigzag 會直接結束。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 有檔案在下載時，從 Dock 或在其他 App 裡結束 Zigzag，它現在會來到最前面詢問。視窗縮在 Dock 裡時會重新出來詢問。以前提示可能被其他 App 擋住，或者 Zigzag 不問就結束。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 開著「結束前詢問」時，只開著 Zigzag Mini 或彈出式視窗，或者 Zigzag 的視窗都縮在 Dock 裡，按 ⌘Q 現在也會詢問；視窗在 Dock 裡時，會有一個重新出來詢問。以前 Zigzag 會直接結束。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 歡迎視窗開著時，按 ⌘N 或點按 Dock 裡的 Zigzag 圖示，現在只會把它帶到最前面。以前每次還會多出一個看不見的瀏覽器視窗，從 Arc 或 Dia 匯入的開啟的分頁可能會跑到那裡面。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 其他分頁裡有開啟 App 的詢問在等著時，你正在看的網頁現在也能照常詢問：點按「啟動會議」，詢問會直接出現在目前的網頁上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 網頁上的按鈕在新視窗中開啟郵件或 App 連結時，不會再留下一個空分頁。Zigzag 會在你點按的網頁上詢問，「一律允許」在那裡也有效。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 網頁要開啟 App 時，如果你沒勾選「一律允許」就點了開啟，App 只會開啟一次。會議網頁緊接著重複送出連結時，不會再把 App 開啟第二次。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 分頁休眠過，或者網頁被 macOS 結束，回去時需要重新載入；現在即使沒等它載入完就離開，網頁回來時仍在你原來的位置，輸入的文字也還在。以前兩者都可能遺失。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 分頁休眠過，或者網頁被 macOS 結束，需要重新載入卻載入不了（例如沒有連上網路）時，等它能載入了，仍會回到你原來的位置，輸入的文字也還在。以前兩者都會遺失。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 網頁重新載入期間輸入、之後已經傳送或刪除的文字，不會在載入完成後又出現在輸入框裡。以前如果中途切換過別的分頁，就可能這樣。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 網頁遲遲沒有回來，或者你按了停止，最後的畫面消失後，卡片上會顯示網站的圖像和名稱。以前卡片是空白的。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 網頁在背景被 macOS 結束後，如果你已經重新載入過（例如用「重新載入網頁」），切換到這個分頁時不會再載入一次。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在 Zigzag 讓分頁休眠的那一刻回到它，它現在會保持喚醒。以前網頁可能會消失，並在你眼前重新載入。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 用 ⌘W 或 ⌫ 關閉選取的列，或用「清除」、「關閉其他分頁」、關閉群組或分割顯示一次關閉多個分頁時，每個有可能遺失變更的頁面現在都會像關閉單一分頁一樣詢問「要離開此頁面嗎？」，選「留下」就全部保持開啟。移除已開啟的固定網頁或收藏時也會詢問。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 你已切換到別的分頁，而原本的頁面還在詢問「要離開此頁面嗎？」時，再次關閉那個分頁或它所在的視窗，現在會把這個詢問重新顯示到前面，不再毫無反應。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 用 ⌫ 移除選取的分頁和固定網頁後，按一次 ⌘Z 不僅會恢復分頁，原本開啟的固定網頁也會一起回來。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 開啟分頁概覽時，關閉前需要詢問的頁面現在會連同問題一起顯示，不再被概覽擋住。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在背景分頁裡載入的外語網頁，現在會在你切換到它的分頁時提示翻譯；如果這種語言設為「一律翻譯」，就會直接翻譯。以前只有在你眼前載入的網頁才會這樣。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 翻譯網頁時，進度提示不再頂掉「復原」或其他提示，切換到別的分頁也不會再讓那則提示消失。是否翻譯網頁的詢問會等那則提示消失後再出現。關於某個網頁翻譯的提示，現在會在你離開它的分頁時收起。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 網頁剛開始翻譯時點開連結，下一個網頁不會再明明還是原文卻顯示為已翻譯。它會照常提示翻譯或自動翻譯。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 從「正在播放」卡片暫停分頁後，再回到這個分頁，或在 Zigzag Mini 中開啟它，網頁自己的播放按鈕現在可以正常使用了。以前要先離開這個分頁，再按卡片上的「播放」，裡面的內容才能繼續播放。通話和遊戲的聲音在網頁上沒有播放按鈕，在網頁裡按一下或按任意鍵就會接著播放。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 分頁還在等延伸功能的頁面時（例如剛重新啟動後），你在裡面打開別的網站，現在會一直留在那個網站，不會再跳到延伸功能的頁面或「此延伸功能不在這裡」的提示。已關閉的延伸功能，它的頁面現在會馬上說明。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 點按一個載入很慢的連結，再點按另一個，新頁面出現之前，網址會一直是你看到的頁面的網址。以前舊頁面還在顯示時，網址就可能變成第二個連結的網址。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在更新需要管理者密碼的 Mac 上，Zigzag 不會再突然要求輸入密碼。更新會在更新卡片上等著，按一下「更新」後才會要求輸入密碼。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 關閉「Beta 版更新」後，已經下載好的 Beta 版現在也會被捨棄。以前，下次結束或重新啟動 Zigzag 時它還是會被安裝。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 沒有打開任何視窗時，「檢查更新…」現在也會給出結果：會打開一個帶有你的分頁的視窗，並在裡面顯示結果。「密碼」等其他 Zigzag 視窗在前面時，瀏覽器視窗會移到前面來顯示結果。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Zigzag 正在自行檢查更新時，選擇「檢查更新…」現在也會給出結果。以前，「正在檢查更新…」可能會直接消失，沒有任何結果。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 找到更新但無法下載或安裝時，Zigzag 現在會說明無法更新，而不是說無法檢查更新。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 重新載入送出表單後開啟的頁面（例如下單或發文後的頁面）時，現在會先詢問「要再次傳送此表單嗎？」。回到需要重新載入的這類頁面，或 Zigzag 因頁面停止運作、分頁休眠而重新載入時也一樣。選「取消」不會傳送任何內容。以前會直接再次傳送表單，不會詢問。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 一開啟頁面就要求輸入名稱和密碼的網站，現在又能看到登入表單了。以前表單其實在，只是看不見，頁面看起來像一直在載入。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- PDF 或閱讀器蓋住頁面時，頁面的詢問（例如網站登入）現在會顯示在最上面。以前會被擋在下面，看不見。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在已固定的網頁或收藏上按住 ⌘ 點按的連結，現在會按點按的順序排在分頁的最上面。以前順序是反的。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 收藏在另一個空間裡也開著時，對它按 ⌘W 會讓你留在目前的空間，不再跳到另一個空間。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 和分頁並排的收藏，在另一個空間裡使用時現在會單獨顯示，回到分頁所在的空間後，兩者又會並排顯示。以前在那邊點按它會結束分割顯示。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 收藏裡的分割顯示在另一個空間打開時，現在會一直保持並排。以前在那裡固定或移動別的內容後，畫面上可能只剩其中一個網頁。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 你在別的空間時，如果某個空間原本顯示的分頁被關閉或移走，回到那裡會顯示它最近用過的分頁，而不是空白網頁。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 對正在看的已固定網頁選擇「移到空間」，現在會和一般分頁一樣，轉到它旁邊的分頁或你之前看的網頁。以前移走的網頁還會留在畫面上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在另一個視窗或另一台 Mac 上移除收藏後，這裡還開著的網頁現在就是一般分頁。以前按 ⌘W 或點它的 × 可能沒有反應。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在分割顯示中點過另一個網頁再回來後，對連結打開的網頁按 ⌘W，現在會回到連結所在的網頁，分割顯示仍留在畫面上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 對已固定網頁旁邊的分頁選擇「新增到收藏」，只會加入這個分頁，已固定的網頁仍然固定。以前兩個都會進收藏。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 把已固定網頁旁邊的分頁移到另一個空間後，你會留在已固定的網頁上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 會跟隨目前分頁的延伸功能，現在在你切換到另一個空間時也能跟上。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 深色模式下，檔案上方的「預覽」和「原始」、「設定 › 網路」裡的「代理」這類切換選項，現在會和淺色模式一樣，把選取的一項顯示得更亮、微微凸起。以前很難看出選的是哪一項。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在分頁中開啟檔案時，「已複製連結」這類提示和尋找列現在會顯示在帶有檔案名稱的那條列下方，不再擋住上面的按鈕。Zigzag Mini 裡也一樣。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在 CSV 檔案中，數字欄的標題現在和數字一樣靠右對齊。Markdown 檔案裡已勾選的工作和 Zigzag 自己的勾選框樣式一致，並使用目前空間的顏色。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 錯誤頁面上，「詳細資訊」裡的文字現在在任何語言下都不會超出較窄的頁面；「複製」顯示「已複製」後片刻就會恢復；「設定 › 網路」這樣的位置也不會再被拆成兩行。日文裡略過憑證警告的按鈕現在也和其他語言一樣寫明「仍要」。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 網站要求使用相機、位置或通知時，圖示現在和問題的其他部分對齊，允許之後的提示也用同樣的細線圖示。在「網站設定」裡，網站獲准的內容更容易看清，「重設權限」也和上面的各項權限隔開了。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 對內部捲動的網頁截整個網頁後，按「複製」時，「已複製」不會再擋住「儲存」；說明只截到螢幕上那部分的文字，在什麼網頁上都看得清楚。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在下載面板中，正在下載的項目下方的進度列現在能看清還差多少，已取消或檔案已不在的下載也和其他項目一樣清楚。點按正在下載的項目，讓它完成後開啟，它的標記現在會變成目前空間的顏色。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在下載規則、空間規則等表單中，選單現在和欄位一樣寬，還有內容可以捲動時會顯示一條細線。下載規則的說明就在它所解釋的設定正下方。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 「入門」的第一步「開啟一個新分頁」，圓環現在圈出側邊欄裡的「新增分頁」，不再圈住網址。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 「入門」的卡片在深色模式下不再和頁面混在一起，和空間編輯器之間也留出了間距。一行放不下時，卡片只有文字那麼寬，不再橫跨整個頁面。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 側邊欄摺疊成圖示時，分割顯示的幾個頁面現在共用一塊底色，和收藏裡的分割顯示一樣。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 側邊欄裡分割顯示的那一列，在顯示頁面標題時，現在也能看出 AI App 正在使用哪個頁面，標記是和單一分頁一樣的小指標。交給 AI App 的頁面也有標記。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 把 Zigzag Mini 拉窄時，目前的網站會在工具列上保留得更久：先隱藏「在…中開啟」上的快速鍵，再縮短過長的空間名稱。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在淺色影片上，小播放器的按鈕更容易看清了：暫停時的播放按鈕，以及指標所指的按鈕。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 在歡迎視窗中，如果 Mac 上沒有其他瀏覽器，匯入步驟現在會說明可以匯入哪些檔案，並顯示醒目的「選取檔案…」按鈕。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 匯入視窗會在每個未選取的瀏覽器旁顯示一個空心圓圈，讓你知道可以選它。停止匯入時，不再說密碼在側邊欄中；「復原」也會清楚說明移除了什麼。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 新分頁裡，側邊欄網址欄位中的文字不會再被截斷，任何語言都一樣，摺疊的側邊欄展開變寬時也是如此。在網頁上方的列裡，網址現在位於欄位正中。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 視窗或分割畫面較窄時，書籤頁面列表上方的資料夾名稱現在是一個選單，可以選擇任何資料夾。以前資料夾列表會消失，其他資料夾只能靠搜尋找到。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Chrome 線上應用程式商店裡延伸功能頁面上方的提示列，不再在你新增之前就說這個延伸功能可在 Zigzag 中使用；只有再試一次可能有用時，才會出現「再試一次」。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 一些較淡的文字和線條更容易看清了：瀏覽記錄、封存和書籤裡的網站和時間，指令列裡的附加資訊，空勾選框的邊框，以及兩個網頁並排時你不在的那一頁的頂列。 ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))

## [1.1.0] - 2026-12-18

### 新功能
- 在頁面的右鍵選單中選擇「在 Zigzag Mini 中開啟區塊」，可以只讓頁面的一部分保持可見，例如食譜的材料：點一下那部分，它就會在開啟「保持置頂」的 Mini 中開啟，並縮放至視窗大小。Mini 工具列上的「顯示整頁」會帶回其餘部分。感謝 [Lakeland97](https://github.com/Lakeland97)。([#784](https://github.com/ZigaoWang/zigzag/issues/784))
- 在空間的右鍵選單中選擇「按名稱排序」，會把已固定的資料夾和已固定分頁按名稱排好，資料夾在前，每個資料夾裡面也一樣。已固定的分割顯示保持在一起，按一次 ⌘Z 就能全部還原。感謝 [datarip](https://github.com/datarip)。([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 「設定 › Zigzag Mini」新增「不使用時隱藏 Mini 的工具列」，預設關閉：Mini 視窗顯示整個頁面，指標移到頂部附近時工具列才會降下來。編輯位址或在頁面中尋找時它會一直顯示。已開啟的 Mini 會立即跟著變，頁面上的 Mini 工具列保持原樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#979](https://github.com/ZigaoWang/zigzag/issues/979))
- 「設定 › 搜尋 › 搜尋範圍」可以選擇指令列搜尋哪些內容：開啟的分頁、收藏、已釘選分頁、書籤、瀏覽記錄、已封存分頁和指令。預設和以前一樣全部開啟，輸入的網址和網頁搜尋始終可用。感謝 [datarip](https://github.com/datarip)。 ([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 代理擴充功能的 PAC 指令碼現在可以使用了，例如 SwitchyOmega 的自動切換：每個網站依指令碼的選擇直接連線，或透過 HTTP、HTTPS、SOCKS 代理，某個代理無法連線時會嘗試清單中的下一個。指令碼出錯會回報給擴充功能，網頁隨後直接連線，除非擴充功能要求必須使用它的指令碼。 ([#701](https://github.com/ZigaoWang/zigzag/issues/701))
- 終端機裡的程式設計代理可以用 `zigzag` 指令使用 Zigzag：和 AI App 相同的工具，僅在「允許 AI App 使用 Zigzag」開啟時，且僅限你在「設定 › 自動化」中允許的分頁，和其他 App 一樣可用橫條上的「停止」叫停。「Zigzag › 安裝命令列工具…」會把它連結到 ~/.local/bin，`zigzag skill` 會輸出代理需要知道的內容。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。 ([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- 「設定 › 外觀」新增「Dock 圖示跟隨空間」，預設關閉：Zigzag 在 Dock 和 ⌘Tab 中的圖示會變成你所在空間的顏色，切到別的 App 時也保持這個顏色。私密瀏覽視窗不會改變它。感謝 [Lakeland97](https://github.com/Lakeland97)。([#681](https://github.com/ZigaoWang/zigzag/issues/681))
- 已固定分頁的選單裡有了「顯示為方塊」，可以只把這一個分頁變成收藏下方的方塊，這樣同一個空間裡一些已固定分頁是方塊，其餘仍是帶名字的列。「顯示為列」可以改回來。把列拖到方塊之間它就變成方塊，把方塊拖到列之間它就變成列。沒改過的已固定分頁和以前一樣，按「設定 › 側邊欄 › 已固定分頁顯示為方塊」顯示。感謝 [farfromrefug](https://github.com/farfromrefug)。([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- 把側邊欄拖窄，它會收合成一欄圖示；再拖窄就隱藏。收合後，收藏、已固定分頁和分頁以圖示留在視窗邊上，上方是視窗按鈕、上一頁、下一頁和重新載入，最下方是目前空間。顯示 › 將側邊欄收合為圖示也能收合，隱藏側邊欄（⌃S）會照你離開時的樣子把它帶回來。 ([#737](https://github.com/ZigaoWang/zigzag/issues/737))
- Zigzag 中同時有勾選和快速鍵的選單（例如空間按鈕的選單和開發者工具），勾選現在像 Mac 內建選單一樣放在最前面，不會再蓋住快速鍵。 ([#737](https://github.com/ZigaoWang/zigzag/issues/737))
- 「設定 › 一般」裡的「還原…」現在不只能還原你的資料，還能回到上次更新前的版本。Zigzag 更新時會保留那一個之前的版本，連同更新前的空間、分頁和瀏覽記錄一起放回去，並在那個版本中重新啟動。退回前的版本不會再自動安裝，更新的版本照常會裝。感謝 [Lakeland97](https://github.com/Lakeland97)。([#720](https://github.com/ZigaoWang/zigzag/issues/720))
- 「設定 › 分頁 › ⌃Tab 切換到」多了第三個選項「這個空間裡最近用過的分頁」：⌃Tab 只在你所在空間裡最近用過的分頁之間切換，包括這個空間的收藏和固定分頁，不會把你帶到別的空間。感謝 [fatyzzz](https://github.com/fatyzzz)。([#746](https://github.com/ZigaoWang/zigzag/issues/746))
- 設定 › 隱私新增「在私密瀏覽視窗中顯示收藏和已固定分頁」，預設開啟。關閉後，私密瀏覽視窗的側邊欄只會顯示它自己的分頁，不顯示收藏、已固定分頁和資料夾，⌘1–⌘9 也只算這些分頁。一般視窗始終照常顯示。感謝 [pranitnaik43](https://github.com/pranitnaik43)。([#885](https://github.com/ZigaoWang/zigzag/issues/885))
- 「顯示 › 分割顯示 › 新增分割顯示」（⌃⇧=）可以像 Arc 一樣在目前頁面旁開啟一個頁面：命令列和按 ⌘T 時一樣出現，你選的或輸入的內容會以分割顯示在右邊開啟。按 Esc 則一切不變。可以在「設定 › 鍵盤快速鍵」裡改成別的按鍵。([#931](https://github.com/ZigaoWang/zigzag/issues/931))
- 顯示 › 分割顯示新增「在窗格中顯示下一個分頁」和「在窗格中顯示上一個分頁」（⌃⌘] 和 ⌃⌘[）：你所在的窗格會顯示側邊欄中的下一個或上一個分頁，原本那個頁面回到它自己的那一列。其他頁面不變，所以可以一邊開著筆記，一邊在另一側逐一查看分頁。([#932](https://github.com/ZigaoWang/zigzag/issues/932))
- 在分割顯示中把分頁拖到某個頁面的中間，現在會取代那個頁面，被取代的頁面會變回一個獨立的分頁：左邊是文章、右邊是 Notion 時，把另一篇文章拖到左邊頁面的中間，分割顯示仍是兩個頁面。整個頁面會醒目顯示，卡片顯示「在此處開啟」。拖到靠近頁面邊緣的地方，仍會像以前一樣分割頁面。([#933](https://github.com/ZigaoWang/zigzag/issues/933))
- 用 ⌘T 搜尋時，開著的 Zigzag Mini 視窗也會出現：輸入 Mini 標題或網址的一部分，選擇「切換到 Mini」，那個視窗就會來到最前面，縮到 Dock 裡也一樣。私密視窗只列出自己的 Mini；在「設定 › 搜尋 › 搜尋範圍」裡關掉開啟的分頁，Mini 也不會出現。有 Mini 開著時，側邊欄「下載項目」旁會出現一個 Zigzag Mini 按鈕，顯示開著幾個：點它列出這些 Mini，選一個就把它帶到最前面，點 × 就關掉它。感謝 [bkonia](https://github.com/bkonia) 的建議。([#304](https://github.com/ZigaoWang/zigzag/issues/304))
- Dock 圖示選單裡的「在 Finder 中顯示問題報告」會寫好問題報告並在 Finder 中顯示，視窗或選單列沒反應時也能用。報告也會寫明那一刻點按和按鍵送到了哪裡。 ([#993](https://github.com/ZigaoWang/zigzag/issues/993))
- ⌘-點擊和 ⇧-點擊可將側邊欄資料夾與分頁及固定頁面一起選取。可一起拖曳選取的列，或透過右鍵選單移動它們，按一次 ⌘Z 即可全部還原。感謝 [datarip](https://github.com/datarip)。([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 在「設定 › 個人資料」中拖移個人資料即可變更順序，第一個始終在最前面。這個順序會用在所有列出個人資料的地方，例如空間的「個人資料」選單和「移到空間」。個人資料現在也可以有圖示，符號或表情符號都可以：點按它的面板頂端的圖片即可選擇。圖示會顯示在原本個人資料圖片的位置，順序和圖示都會透過 iCloud 同步。 ([#994](https://github.com/ZigaoWang/zigzag/issues/994))
- 有不只一份個人資料時，檔案 › 從其他瀏覽器匯入… 會列出你的其他 Zigzag 個人資料，例如 Zigzag (工作)：選一份，就能把它的書籤直接帶到「匯入到」所選的個人資料，不用先匯出再匯入。它的書籤列進到你的書籤列，其餘進到其他書籤，資料夾一起過來，不會重複加入，停止後按「復原」就能收回。書籤來源的個人資料保持不變。書籤 › 匯入書籤… 也會列出你的其他個人資料。 ([#995](https://github.com/ZigaoWang/zigzag/issues/995))
- 在「設定 › 網路」中可為每份個人資料設定代理。「系統」和以前一樣使用 Mac 的設定；「直接連線」即使 Mac 指定了代理也不經過代理；「手動」經由你輸入的 HTTP、HTTPS 或 SOCKS5 伺服器，選填的使用者名稱和密碼只會儲存在這台 Mac 的鑰匙圈中，也能設定不使用代理的位址。私密瀏覽視窗使用其個人資料的設定，設定只保留在這台 Mac 上。設定了代理的延伸功能在開啟期間仍然優先，設定中會顯示是哪一個。感謝 [Herb-jdk22](https://github.com/Herb-jdk22)。([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 「設定 › 網路」現在也可以為每個個人資料設定安全 DNS：Cloudflare、Google、Quad9 或你輸入的 DNS over HTTPS 伺服器會加密查詢該個人資料的網頁和 Zigzag 自己請求的位址；無法連線時，網頁不會改用未加密的查詢，而是直接載入失敗。開啟之前它是關閉的，在「系統」和「直接連線」下生效；如果改由代理查詢位址，設定中會說明。這項設定只留在這台 Mac 上。感謝 [Herb-jdk22](https://github.com/Herb-jdk22)。([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 在側邊欄拖動一列時，現在可以用滑鼠滾輪或觸控板捲動指標下的列表，在本視窗和正拖過的另一個視窗都可以，線條會跟著捲到指標下的列走。在收藏上捲動時，捲動的是收藏。感謝 [datarip](https://github.com/datarip)。 ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 收藏裡或已固定方塊上的分割顯示現在可以加入第三個和第四個頁面：把分頁、已固定分頁或收藏拖到它的中間，和拖到分割顯示的列上一樣。任何頁面都可以拖到另一個頁面的中間，不管它們各自放在哪裡，兩個頁面會留在被拖到的那個頁面所在的位置。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 現在任何分頁都可以固定和加入收藏：設定、瀏覽記錄等 Zigzag 自己的頁面、空白頁，還有空的新分頁。重新打開 Zigzag 後它們也能打開，固定的新分頁會和按 ⌘T 一樣打開：新分頁列出現在目前頁面上方。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 頁面已載入的已固定分頁或收藏，右鍵選單現在和分頁一樣有「重新載入網頁」和「複製分頁」。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 已固定分頁和收藏的選單裡現在也有「以分割顯示開啟」，「新增分割顯示」（⌃⇧=）也能在它們上面用：頁面會在目前頁面旁邊打開，已固定的內容保持不變。在已固定或收藏裡的分割顯示上，新頁面會加入這個分割顯示，最多四個頁面。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 「在窗格中顯示下一個分頁」和「在窗格中顯示上一個分頁」現在在已固定或收藏裡的分割顯示中也能用：窗格會依序顯示旁邊的已固定分頁或收藏，離開的頁面單獨保持固定。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 把分頁拖到已固定或收藏裡的分割顯示旁邊的頁面上，它會加入這個分割顯示；拖到其中一個頁面的中間，它會取代那個頁面，和分頁的分割顯示一樣。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 頁面已載入的已固定分頁或收藏，現在在選單和選單列裡都有「讓網頁休眠」。即時資料夾裡的頁面，選單裡現在也有「重新載入網頁」「複製分頁」「將分頁靜音」和「讓網頁休眠」。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 按住 ⌥，可以把分割顯示裡的一個頁面從側邊欄的列或方塊裡拖出來：它會離開分割顯示，單獨放在你放開的位置；拖到另一個分頁、已固定分頁或收藏的中間，就會加入那一項。不按 ⌥ 時和以前一樣，整個分割顯示一起移動。收藏裡分割顯示的頁面，也可以像已固定的頁面那樣，拖頁面上方的橫條把它拖出來。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 把收藏或已固定方塊拖到側邊欄的列表上時，可以像列一樣拖到分頁或已固定分頁的中間，組成分割顯示。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 把已固定分頁或收藏拖出來，在所有視窗之外放開，會在那裡的新視窗中打開，原本的固定或收藏保持不變。按住 ⌥ 從分割顯示裡拖出的單一頁面也一樣；分頁的頁面會移到新視窗。在新視窗裡按一次 ⌘Z 即可全部恢復原樣。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 「設定 › 側邊欄」的「從螢幕邊緣拉出側邊欄」下新增「只在視窗所在的桌面」，預設關閉：打開後，側邊欄只在瀏覽器視窗所在的 macOS 桌面和顯示器上拉出。有多個 Zigzag 視窗時，螢幕邊緣現在會拉出你所在桌面和顯示器上最近使用的視窗（如果那裡有的話）。感謝 [datarip](https://github.com/datarip)。([#1026](https://github.com/ZigaoWang/zigzag/issues/1026))
- 「設定」新增四個選項，預設都和現在的樣子一樣。關閉「『分頁』字樣」，開啟的分頁上方的文字會換成一條細線；關閉「『新增分頁』列」，側邊欄裡就沒有這一列；把「網址列寬度」設為「寬」，網頁上方的網址會更長；把「網址中的星號」設為「指向時」，只有指向網址時才顯示星號。已固定的網頁一律顯示星號，⌘T 仍然照常新增分頁。([#1030](https://github.com/ZigaoWang/zigzag/issues/1030))
- 「設定 › 外觀 › 網址顯示」可以從「僅網站」改為「完整網址」：側邊欄和網頁上方的列會同時顯示網址的其餘部分。網站部分顏色較深，網址太長時只省略末尾，不會省略網站。感謝 [farfromrefug](https://github.com/farfromrefug)。([#1036](https://github.com/ZigaoWang/zigzag/issues/1036))
- 把多個連結（每行一個）貼到 ⌘T 或網址中，第一列就能依序在分頁中開啟全部連結，切換到某個分頁時才載入。連結前帶標題的行和 Markdown 連結也可以，超過 10 個連結會先詢問，按一次 ⌘Z 就能全部關閉。感謝 [farfromrefug](https://github.com/farfromrefug)。([#1037](https://github.com/ZigaoWang/zigzag/issues/1037))
- 「設定 › 外觀 › 在空白網頁顯示搜尋」（預設關閉）會在空間沒有開啟分頁時，在標誌下方顯示搜尋欄位和你的收藏。點一下搜尋欄位或直接開始輸入，指令列就會在原位開啟。私密瀏覽視窗只有搜尋欄位。感謝 [ethdev279](https://github.com/ethdev279)。([#1035](https://github.com/ZigaoWang/zigzag/issues/1035))

### 變更
- 在側邊欄拖動固定頁面和檔案夾時，會正好落在線條指示的位置。在開啟的檔案夾名稱正下方放開，會放進它的最上面；在它最後一行下方，往右移一格就留在檔案夾裡。拖著停在關著的檔案夾上它會打開，靠近列表上下邊緣時列表會捲動，空檔案夾保持原位，一次 ⌘Z 就能復原移動。感謝 [datarip](https://github.com/datarip)。([#729](https://github.com/ZigaoWang/zigzag/pull/729))
- 把分頁或固定列拖到另一個視窗的側邊欄，會落在那個視窗線條指示的位置，選取的分頁也會一起過去。在那個視窗的固定列之間放開的分頁會固定在那裡，放在它的收藏上的會變成收藏。感謝 [datarip](https://github.com/datarip)。 ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 在側邊欄拖動一列時，半透明的副本現在掛在指標的右下方，指示落點和縮排的線條不再被副本擋住。感謝 [datarip](https://github.com/datarip)。 ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 在從螢幕邊緣拉出的側邊欄裡，點按休眠分頁的卡片，現在會在面板裡原地喚醒它的頁面，直接就能輸入，和點按沒在休眠的頁面一樣。以前面板會收起，瀏覽器視窗帶著那個分頁跳到前面。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#797](https://github.com/ZigaoWang/zigzag/issues/797))
- 指標移到摺疊成圖示的側邊欄上，側邊欄現在會立刻在原地變寬，移開就重新摺疊：什麼都不會移動，圖示和按鈕旁邊顯示名稱，網址列在視窗按鈕旁邊，分割顯示每個頁面佔一列。「顯示 › 側邊欄」和右鍵點側邊欄按鈕可以選擇展開、摺疊或隱藏。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 側邊欄摺疊成圖示時，收藏和分頁現在緊接著視窗按鈕往下排。指標移上去，上一頁、下一頁、重新載入和側邊欄按鈕會出現在視窗按鈕旁邊，網址在它們下面，其他東西都不動。空間鍵的選單不再用勾號，而是把你所在空間的圖示和名稱顯示成強調色，所有項目都對齊了。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 側邊欄按鈕和 ⌃S 現在會打開摺疊的側邊欄，而不是把它隱藏；關掉打開的側邊欄時，依「設定 › 側邊欄 › 側邊欄關閉時」裡選的方式：像以前一樣隱藏，或摺疊成圖示。在「顯示 › 側邊欄」裡選「摺疊」或「隱藏」，或把側邊欄拖窄到摺疊或隱藏，也會改成這個選擇。如果你的側邊欄本來就是摺疊的，它一開始就是「摺疊成圖示」，你那邊什麼都不會變。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 摺疊成圖示的側邊欄更舒展了：方塊之間、分割顯示的頁面之間現在都隔 4 點，不管摺疊還是變寬，圖示之間的距離都和打開的側邊欄裡每列的間距一樣。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 指標移到摺疊成圖示的側邊欄上時，側邊欄按鈕、上一頁、下一頁、重新載入和網址現在都和展開的側邊欄裡的位置一樣：側邊欄按鈕緊接在視窗按鈕後面，另外三個在另一端。全螢幕時也一樣。 ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))

### 修正
- 在從螢幕邊緣拉出的側邊欄裡，指標停在已固定分頁或收藏的方塊上，現在會像停在分頁的列上一樣，把它的頁面拉到側邊欄旁邊。分割顯示或方塊群組的方塊上，出來的是指標下那一部分的頁面。 感謝 [Lakeland97](https://github.com/Lakeland97) 的回報。 ([#982](https://github.com/ZigaoWang/zigzag/issues/982))
- 即時資料夾現在會保留只有 magnet: 連結的訂閱項目，並用連結裡的名稱當標題。開啟一個會交給你的連結規則或開啟 magnet 連結的 App，不會留下分頁。 感謝 [Lakeland97](https://github.com/Lakeland97) 的回報。 ([#976](https://github.com/ZigaoWang/zigzag/issues/976))
- 開啟「雙指捏合以顯示所有分頁」時，在地圖或其他自行處理捏合的頁面上捏合，觸控式軌跡板和觸控螢幕上的捏合都會留在頁面裡，不再顯示所有分頁。感謝 [Lakeland97](https://github.com/Lakeland97)。([#974](https://github.com/ZigaoWang/zigzag/issues/974))
- 網址列設為「自動隱藏」時，載入時就開啟捲動回報的頁面會繼續跟隨捲動，游標移到視窗頂端會讓列回來；在「顯示所有分頁」中用觸控式軌跡板在卡片上向外捏合會開啟該卡片。感謝 [Lakeland97](https://github.com/Lakeland97)。([#972](https://github.com/ZigaoWang/zigzag/issues/972))
- 在側邊欄裡拖到新位置的列，放開後一定會顯示出來，即使 Mac 的顯示器剛好在那時關閉。之前它可能一直看不見，直到列表重新繪製。 ([#969](https://github.com/ZigaoWang/zigzag/issues/969))
- 「網站搜尋」現在會在你在網站的文字欄位中按下 Enter 鍵，且抵達的網址中有一個新的或變更過的查詢參數、其值與你輸入的內容完全相同時記住這個網站，就像 Yandex 那樣，因此搜尋框不送出一般 HTML 表單的網站也能被記住。它會等待 Enter 鍵發起的跳轉，忽略其他參數也帶有這些字詞、或先前網址裡已有這些字詞的網址，而且單純造訪網站時絕不會取得它的 OpenSearch 描述；如果網頁在搜尋過程中指明了描述，仍會優先使用它。感謝 [Lakeland97](https://github.com/Lakeland97)。([#791](https://github.com/ZigaoWang/zigzag/issues/791))
- 已固定分頁和收藏有幾千個時，在指令列裡輸入也跟手了。Zigzag 不再每輸入一個字就把它們全部過一遍，結果和網址自動完成都和以前一樣。感謝 [datarip](https://github.com/datarip)。([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 在指令列自動完成的網址上接著輸入時，自動完成的其餘部分會一直顯示。以前每輸入一個字，都會短暫退回到只有你輸入的部分。感謝 [datarip](https://github.com/datarip)。([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 已固定分頁和收藏有幾千個時，變更或 iCloud 同步後儲存它們，視窗不會再卡一下。感謝 [datarip](https://github.com/datarip)。([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 在「設定 › 隱私 › 網站」裡更改或移除某個網站的使用者代理，現在會像在「網站設定」裡一樣，立即重新載入它已開啟的分頁。感謝 [Lakeland97](https://github.com/Lakeland97)。([#860](https://github.com/ZigaoWang/zigzag/issues/860))
- 更新廣告攔截的清單與腳本時，Zigzag 不再向代管它們的網站報出自己的名稱：這些下載以及設定時取得的圖示，現在送出的瀏覽器識別與你開啟的網頁相同。 ([#816](https://github.com/ZigaoWang/zigzag/issues/816))
- 儲存的密碼、「保留 Cookie」以及開在同一網站分頁旁邊的新分頁，現在會把國際化網域名稱的各個部分（例如 shop.bücher.de 和 www.bücher.de）當作同一個網站，和其他網域一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#857](https://github.com/ZigaoWang/zigzag/issues/857))
- 這台 Mac 上網址像 app.localhost、127.0.0.2 或 [::ffff:127.0.0.1] 這樣的程式，現在在 Zigzag 檢查的所有地方都算作這台 Mac，和 localhost、127.0.0.1 一樣：延伸功能連到它的 WebSocket 能連上，下載規則也能把連結傳給它。感謝 [Lakeland97](https://github.com/Lakeland97)。([#855](https://github.com/ZigaoWang/zigzag/issues/855))
- 從已固定分頁、收藏或已安裝 App 打開 Apple 或 SAML 登入頁的連結，現在和其他登入頁一樣留在原處；「瀏覽記錄」選單現在也不再列出網站的 /login 頁面這類登入頁，和 Google、Microsoft 的登入頁一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#858](https://github.com/ZigaoWang/zigzag/issues/858))
- 匯出資料時，歷史記錄很長也不會再卡住 Zigzag：備份在背景讀取和編碼，耗時較長時會顯示通知和「取消」，之後才出現儲存面板。無法存下全部檔案的匯出現在不會留下任何檔案，並會如實說明，而不是在有檔案留下時提示什麼都沒儲存。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#839](https://github.com/ZigaoWang/zigzag/issues/839), [#876](https://github.com/ZigaoWang/zigzag/issues/876))
- 還原大型備份時不會再卡住 Zigzag：檔案在背景讀取，成千上萬的資料夾、空間或網站規則也能瞬間合併，而不是要等幾分鐘。超過 2 GB 的檔案不會被讀取，而是顯示一則訊息拒絕。 ([#830](https://github.com/ZigaoWang/zigzag/issues/830))
- 「設為預設瀏覽器」現在會在 macOS 沒有變更你的預設瀏覽器時說明，例如在拒絕變更的受管理 Mac 上，並指向「系統設定 › 桌面與 Dock」。取消 macOS 的詢問時，仍然不會有任何提示。感謝 [Lakeland97](https://github.com/Lakeland97)。([#873](https://github.com/ZigaoWang/zigzag/issues/873))
- 在閱讀器中開啟尋找列時按 Esc，現在只會關閉尋找列，文章保持開啟。感謝 [Lakeland97](https://github.com/Lakeland97)。([#918](https://github.com/ZigaoWang/zigzag/issues/918))
- 分頁關閉或其網頁消失後，迷你播放器不再繼續向已關閉分頁的網頁詢問影片。感謝 [Lakeland97](https://github.com/Lakeland97)。([#852](https://github.com/ZigaoWang/zigzag/issues/852))
- 隱藏側邊欄後把它拉出到網頁上方時，浮動的迷你播放器不再擋住它：側邊欄滑出時迷你播放器會讓到一旁，側邊欄收回後再回到原位。感謝 [Lakeland97](https://github.com/Lakeland97)。([#944](https://github.com/ZigaoWang/zigzag/issues/944))
- 含有你所選檔案（可能正在上傳）的分頁，現在會保持喚醒半小時，而不是在看不到時休眠並重新載入、導致上傳被取消。記憶體不足時仍會休眠。感謝 [Lakeland97](https://github.com/Lakeland97)。([#877](https://github.com/ZigaoWang/zigzag/issues/877))
- Zigzag 自己的更新來源和廣告過濾列表現在只透過 https 取得。網頁仍像以前一樣可以載入一般 http，你的 Mac 或網路上的服務也照常可用。感謝 [Lakeland97](https://github.com/Lakeland97)。([#809](https://github.com/ZigaoWang/zigzag/issues/809))
- 就地更新的 App 現在會在檔案夾列表裡顯示新圖像，不會一直顯示舊圖像直到 Zigzag 重新啟動；圖像快取滿了時，最久沒用過的圖像先移除。感謝 [Lakeland97](https://github.com/Lakeland97)。([#866](https://github.com/ZigaoWang/zigzag/issues/866))
- 檔頭裡寫著大到無法計數的尺寸的圖片，現在會像其他讀不了的圖片一樣被拒絕。感謝 [Lakeland97](https://github.com/Lakeland97)。([#828](https://github.com/ZigaoWang/zigzag/issues/828))
- Zigzag 為網站呼叫這台 Mac 上的 App 時，App 的回應現在會在接收過程中到 32 MB 就截斷，標頭到 64 KB 就截斷，所以一直傳個不停的 App 沒辦法佔滿記憶體。感謝 [Lakeland97](https://github.com/Lakeland97)。([#822](https://github.com/ZigaoWang/zigzag/issues/822))
- PDF 的頁面尺寸和文字位置現在無論位元組怎麼對齊都能正確讀取，以半個尺寸或半個方框結尾的回應會被拒絕，不會只用一半。感謝 [Lakeland97](https://github.com/Lakeland97)。([#834](https://github.com/ZigaoWang/zigzag/issues/834))
- Zigzag 的 PDF 檢視器現在同時打開的 PDF 合計最多 1 GB，每次同時打開兩個；超出的 PDF 用 WebKit 內建的檢視器顯示。單一 PDF 仍然可以到 512 MB。以前所有 PDF 合起來沒有上限，還能同時打開六個，可能佔用好幾 GB 記憶體。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#826](https://github.com/ZigaoWang/zigzag/issues/826))
- 有一張巨大圖形或圖片的深色 PDF 頁面，不會再讓 PDF 檢視器一直忙到放棄、改用 WebKit 的檢視器：尋找照片會準時停下，找到的照片保留原本的顏色。PDF 裡照片的位置現在最多只記 256 頁，閱讀很長的 PDF 時記憶體不會越用越多。感謝 [Lakeland97](https://github.com/Lakeland97)。([#832](https://github.com/ZigaoWang/zigzag/issues/832))
- 在文字多到超過 32 MB 的 PDF 裡尋找，現在會什麼都找不到，而不是每次尋找都把全部文字重新讀進記憶體。頁面照常顯示，文字也照常可以選取。感謝 [Lakeland97](https://github.com/Lakeland97)。([#825](https://github.com/ZigaoWang/zigzag/issues/825))
- 透過大量巢狀副本、巨大的濾鏡或接近最大數值的尺寸，被做成會膨脹成巨大圖形的 SVG 圖示或圖片，現在會在繪製前被拒絕，和其他讀不了的圖片一樣。一般的 SVG，包括大地圖和 Illustrator 檔案，照常繪製。感謝 [Lakeland97](https://github.com/Lakeland97)。([#829](https://github.com/ZigaoWang/zigzag/issues/829))
- 瀏覽記錄、書籤和封存頁面現在只執行自己的腳本，不從網路載入任何內容，頁面上顯示的名稱永遠無法在那裡執行程式碼。這些頁面中的文字現在統一在一處跳脫，包括單引號。 ([#864](https://github.com/ZigaoWang/zigzag/issues/864), [#880](https://github.com/ZigaoWang/zigzag/issues/880), [#881](https://github.com/ZigaoWang/zigzag/issues/881))
- 工作階段 Cookie 和分頁的 sessionStorage 現在用鑰匙圈裡的密鑰加密保存，每個個人資料一把，所以複製 Zigzag 的資料夾不會再連帶複製登入狀態。之前的檔案照常讀取，並在下次啟動時加密；讀不到鑰匙圈時，檔案會保留，絕不會換成可讀的副本。感謝 [Lakeland97](https://github.com/Lakeland97)。([#807](https://github.com/ZigaoWang/zigzag/issues/807))
- 擴充功能開始的下載和擷取圖片的檔名，現在和其他下載一樣經過檔名檢查：移除看不見的字元和改變文字方向的字元，名稱不能以點或連字號開頭，過長的名稱依位元組大小截短，確保一定能存到磁碟上。 ([#813](https://github.com/ZigaoWang/zigzag/issues/813), [#814](https://github.com/ZigaoWang/zigzag/issues/814))
- 網站不能再在你剛在別的標籤頁或視窗裡點按或輸入之後，或把腳本說成點按，就跳出通知或 WebRTC 的詢問。現在只有你在這個頁面裡親自點按或按鍵之後才會詢問。 ([#806](https://github.com/ZigaoWang/zigzag/issues/806))
- 網站的圖示現在只會從真正公開的位址取得，依它的名稱解析到的位址來檢查。以前 Zigzag 只看名稱，網頁可以把圖示指向這台 Mac，或它所在網路裡的路由器、印表機、NAS，讓 Zigzag 自己送出請求；重新導向現在也同樣檢查。在自行解析名稱的代理伺服器後面，例如 Clash 的 fake-IP 模式，圖示照樣透過代理伺服器取得。 ([#803](https://github.com/ZigaoWang/zigzag/issues/803))
- 擴充功能的「覆寫」現在只會取代這個擴充功能真正存下的那個檔案，不會取代之後佔用這個名稱的檔案，例如它的下載失敗了，或那個檔案是你自己建立的。這時下載會用新名稱存在旁邊。 ([#815](https://github.com/ZigaoWang/zigzag/issues/815))
- 頁面的深色外觀從一開始就是對的。以前標籤頁的第一個頁面會用「沒有位址」的設定開始，網站自己的修正（例如 IMDb 的）要等關掉再打開深色頁面才會生效，已經變深的頁面也不會接受之後才到的修正。 ([#794](https://github.com/ZigaoWang/zigzag/issues/794))
- 網站不能再透過頁面腳本傳送訊息的處理常式名稱認出 Zigzag：每個名稱都在 Zigzag 啟動時隨機產生，網站找 `zigzagPageError` 或任何它知道的名稱都找不到。 ([#804](https://github.com/ZigaoWang/zigzag/issues/804))
- 沒有任何空間的資料庫檔案現在會像無法讀取的檔案一樣被放到一旁，啟動時顯示提示，而不會被新的資料庫覆蓋。以前，其中的所有收藏、分割畫面和設定都會被取代。 ([#841](https://github.com/ZigaoWang/zigzag/issues/841))
- 打開 Zigzag 時如果瀏覽記錄檔案被佔用，你瀏覽的頁面在結束時不會再遺失：Zigzag 會繼續嘗試開啟檔案，開啟後儲存這些頁面，如果一直被佔用會提示一次。匯入瀏覽記錄現在要麼全部加入，要麼一頁都不加，失敗時會告訴你。 ([#844](https://github.com/ZigaoWang/zigzag/issues/844), [#845](https://github.com/ZigaoWang/zigzag/issues/845))
- 結束時的提示現在只計算會暫停、下次啟動後能繼續的下載，並清楚說明哪些會被取消，例如頁面自己產生的檔案或私密視窗裡的下載。下載項目列表也會在 Zigzag 結束前寫入磁碟。 ([#846](https://github.com/ZigaoWang/zigzag/issues/846), [#869](https://github.com/ZigaoWang/zigzag/issues/869))
- 匯入過程中停止匯入或關閉匯入視窗時，現在會先詢問，並說明已經匯入的內容：「保留已匯入的內容」會將摘要留在畫面上，「復原」會收回此前匯入且此後未發生變化的空間、書籤、密碼、瀏覽記錄和登入狀態。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#872](https://github.com/ZigaoWang/zigzag/issues/872))
- 書籤、下載項目和下載規則現在能察覺由較新版本 Zigzag 寫入的檔案或無法讀取的檔案：較新的檔案保持原樣，絕不會被覆寫；無法讀取的檔案會放在旁邊保留，並有提示說明，而不是讓清單直接從空白開始。 ([#840](https://github.com/ZigaoWang/zigzag/issues/840))
- 從螢幕邊緣拉出的側邊欄裡的頁面，不會再讓瀏覽器頁面一片空白、沒有分頁能接收鍵盤，直到重新啟動 Zigzag。收起途中被打斷的頁面現在總會回到它的分頁。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#798](https://github.com/ZigaoWang/zigzag/issues/798))
- 點進從螢幕邊緣拉出的側邊欄裡的頁面後，把指標移開，鍵盤會回到你原本在用的 App，而不是把瀏覽器視窗帶到前面。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#799](https://github.com/ZigaoWang/zigzag/issues/799))
- ⌘L 會在網址顯示的地方直接編輯網址，並選取它：在網頁上方的列中，或在側邊欄中。隱藏側邊欄、網頁上方也沒有列時，現在會在你所在的分割頁面上方的列中打開，或在網頁頂端、列中網址所在的位置打開，而不是在視窗中間打開指令列。 ([#733](https://github.com/ZigaoWang/zigzag/issues/733))
- 在「尋找」顯示很多符合項目時捲動 PDF 也很流暢。以前每個捲進視野的頁面都要把文件裡所有符合項目過一遍，找出自己的。感謝 [fatyzzz](https://github.com/fatyzzz)。([#776](https://github.com/ZigaoWang/zigzag/pull/776))
- 固定網頁很多時，網站圖示陸續到來的過程中側邊欄不再變慢。以前每來一個圖示，每一列固定網頁都要把整個資料庫重新找一遍，看是不是自己的。感謝 [fatyzzz](https://github.com/fatyzzz)。([#777](https://github.com/ZigaoWang/zigzag/pull/777))
- 檢查網站能做什麼（每個網頁和分頁都會做）不再每次都把所有保存的網站權限重新過一遍，所以保存的回覆和分頁很多時，佔用主執行緒的時間更少。只有在權限有變動後才重新彙整。感謝 [fatyzzz](https://github.com/fatyzzz)。([#778](https://github.com/ZigaoWang/zigzag/pull/778))
- 在分頁裡打開裝著幾百個 App 的資料夾瀏覽時，不再一遍遍重畫每個圖示：Zigzag 存夠 400 個圖示後，每來一個新的只放掉一個，而不是全部清空。感謝 [fatyzzz](https://github.com/fatyzzz)。([#779](https://github.com/ZigaoWang/zigzag/pull/779))
- 在「瀏覽記錄」頁面移除某個網站的所有網頁現在很快，即使你造訪過這個網站幾千次。以前 Zigzag 一頁一頁地刪，可能會有一陣子沒有回應。感謝 [fatyzzz](https://github.com/fatyzzz)。([#780](https://github.com/ZigaoWang/zigzag/pull/780))
- 拖移指令列更跟手了。以前拖移時滑鼠每動一下，Zigzag 都要把你的分頁、書籤和瀏覽記錄重新排序一遍，即使列表的空間沒變。感謝 [fatyzzz](https://github.com/fatyzzz)。([#782](https://github.com/ZigaoWang/zigzag/pull/782))
- Zigzag 打開後的第一次儲存不再把每個分頁的上一頁和下一頁記錄重新寫到磁碟上。以前即使什麼都沒變也會全部重寫，開著很多分頁時第一次儲存做了很多白工。感謝 [fatyzzz](https://github.com/fatyzzz)。([#783](https://github.com/ZigaoWang/zigzag/pull/783))
- 翻譯很長的頁面不再越往後越慢。以前每一輪都要把還在等待的每一段文字重新看一遍，所以長頁面越往後的輪次花的時間越長。感謝 [fatyzzz](https://github.com/fatyzzz)。([#781](https://github.com/ZigaoWang/zigzag/pull/781))
- 在 Zigzag Mini 或已安裝 App 的視窗裡打開的 PDF，現在和分頁裡一樣用 Zigzag 的 PDF 檢視器顯示，工具列、尋找、縮放和深色頁面都一樣。以前除非分頁移過去時已經在顯示這個 PDF，否則會用 WebKit 內建的檢視器顯示。 ([#901](https://github.com/ZigaoWang/zigzag/issues/901))
- Zigzag 為網站呼叫這台 Mac 上的 App 時，Cookie 只會傳送到它自己的路徑及其下層路徑：/a 的 Cookie 會傳送到 /a 和 /a/b，不再傳送到 /abc。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#821](https://github.com/ZigaoWang/zigzag/issues/821))
- AI App 從你的網頁取得的內容，現在不只在回覆的文字中，在回覆的資料中也標明是網站寫的，所以讀取資料的 App 也知道不能把網頁上的話當作指令。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#819](https://github.com/ZigaoWang/zigzag/issues/819))
- 這份 Zigzag 中缺少 zigzag 指令時，「安裝命令列工具…」現在會用你的語言說明。以前只有這一句是英文。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#878](https://github.com/ZigaoWang/zigzag/issues/878))
- 頁面在閱讀器讀取時變了（例如網站把你轉到別的頁面），閱讀器不會再顯示錯的文章。現在只有你還在打開閱讀器的那個頁面上時，它才會打開。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#850](https://github.com/ZigaoWang/zigzag/issues/850))
- 清除 Cookie 時，現在會說明網站已儲存的資料也會刪除，例如草稿和離線副本，而且無法復原；按鈕叫「清除 Cookie 與已儲存的資料」。以前只說你會結束登入。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#870](https://github.com/ZigaoWang/zigzag/issues/870))
- 在另一台 Mac 上更改的收藏分割版面配置現在會同步過來：兩台 Mac 的分割頁面相同，但比例、方向或拼貼布局不同時，不再各自保留自己的版面配置並互相傳回。 ([#847](https://github.com/ZigaoWang/zigzag/issues/847))
- 釘選在空間裡的分割也一樣：在另一台 Mac 上更改的版面配置現在會同步過來，不再被傳回去。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#914](https://github.com/ZigaoWang/zigzag/issues/914))
- 開啟一個被搬移、刪除或無法啟動的已安裝 App 時，現在會說明原因，並提供「重新安裝」和「在 Finder 中顯示」，而不是什麼也不做。已安裝 App 的小 App 也只會在程式碼簽署有效的 Zigzag 中開啟。 ([#875](https://github.com/ZigaoWang/zigzag/issues/875), [#835](https://github.com/ZigaoWang/zigzag/issues/835))
- WebKit 更新拿掉它所用的私有開關時，「防止 WebRTC 洩漏 IP 位址」不會再悄悄失效：如果你開著這項保護，WebRTC 會在所有網站上繼續封鎖，「設定 › 隱私」會說明這個開關已經沒了，你仍可在那裡關閉保護。保護關閉時，網頁照常可以使用 WebRTC。感謝 [Lakeland97](https://github.com/Lakeland97)。([#812](https://github.com/ZigaoWang/zigzag/issues/812))
- 你選擇信任的本機伺服器憑證，現在只在你信任它的那個個人資料裡有效，不會再讓其他個人資料也不再警告。以前信任過的伺服器，在你現有的每個個人資料裡都繼續受信任。開發者模式現在只為這台 Mac 上的頁面接受本機伺服器的憑證，不再為別處列出的網站接受。感謝 [Lakeland97](https://github.com/Lakeland97)。([#810](https://github.com/ZigaoWang/zigzag/issues/810), [#811](https://github.com/ZigaoWang/zigzag/issues/811))
- 網站權限和記住的用戶端憑證現在屬於你給出它們的那個個人資料。在一個個人資料裡對相機、麥克風、位置、通知、彈出式視窗、下載、App 或憑證的回答，不再在其他個人資料裡生效；「重設權限」和「全部重設…」也只清除那個個人資料的回答。你以前給出的回答會保留在你現有的每個個人資料裡，所以不會有網站再問一次。感謝 [Lakeland97](https://github.com/Lakeland97)。([#802](https://github.com/ZigaoWang/zigzag/issues/802))
- 「設定 › 搜尋 › 編輯網站」中搜尋位址欄位裡的範例搜尋，現在會用你的語言顯示。下方範例改為顯示「搜尋字詞」標記，而不是編造的搜尋；貼上的位址刪掉了搜尋字詞，例如 `?s=`，現在也能用：被清空的部分就是搜尋字詞的位置。感謝 [Lakeland97](https://github.com/Lakeland97)。([#792](https://github.com/ZigaoWang/zigzag/issues/792))
- 網址列自動完成的結果剛好是「用 Tab 鍵搜尋」的關鍵字時，按 Tab 現在會直接進入該網站的搜尋，和完整輸入關鍵字一樣。以前只會補完這個字。感謝 [Lakeland97](https://github.com/Lakeland97)。([#790](https://github.com/ZigaoWang/zigzag/issues/790))
- 從其他 App 打開、在 Zigzag Mini 中顯示的連結，現在會遵循你的網站規則：Mini 在規則指定的空間裡打開，使用該空間的設定檔和登入狀態，而不是主視窗目前顯示的空間。在 Mini 裡點開的連結仍然留在原處。感謝 [kzbt](https://github.com/kzbt)。([#884](https://github.com/ZigaoWang/zigzag/issues/884))
- 網頁透過擴充功能的代理（例如 ZeroOmega）連線時，網站圖像現在也能載入了。Zigzag 會透過和網頁相同的代理取得圖像，位址檢查和以前一樣。感謝 [chiimagnus](https://github.com/chiimagnus)。([#789](https://github.com/ZigaoWang/zigzag/issues/789))
- 網址列把你輸入的內容自動完成成一個「用 Tab 鍵搜尋」的網站（它的關鍵字，或 yandex.com 這樣的位址）時，現在會顯示「搜尋」和網站名稱，按 Tab 就進入該網站的搜尋，和完整輸入一樣。以前按 Tab 只會補完這個字。→ 和 End 仍然只是接受自動完成。感謝 [Lakeland97](https://github.com/Lakeland97)。([#790](https://github.com/ZigaoWang/zigzag/issues/790))
- 視窗關閉時正在顯示的分頁預覽，不會再不停喚醒 Zigzag，也不會在背景一直替那個分頁拍圖了。感謝 [Lakeland97](https://github.com/Lakeland97)。([#851](https://github.com/ZigaoWang/zigzag/issues/851))
- 關閉彈出式視窗、已安裝 App 的視窗或 Zigzag Mini 時，如果頁面有可能遺失的變更，現在會像關閉分頁一樣詢問「要離開此頁面嗎？」，選「留下」視窗就保持開啟。結束時也會詢問彈出式視窗裡的頁面。感謝 [Lakeland97](https://github.com/Lakeland97)。([#871](https://github.com/ZigaoWang/zigzag/issues/871))
- 「還原…」只能放回部分資料時，Zigzag 現在會在啟動時說明，而不是當作已經成功，還原前資料的備份也會保留。還原根本無法開始時，例如磁碟已滿，Zigzag 會說明，並且不會重新啟動。感謝 [Lakeland97](https://github.com/Lakeland97)。([#837](https://github.com/ZigaoWang/zigzag/issues/837))
- 彈出式視窗裡的憑證警告現在也有能用的「仍要造訪此網站」，和分頁裡一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#856](https://github.com/ZigaoWang/zigzag/issues/856))
- 「安裝為 App」現在只會從網站圖示可以來自的地方取得 App 的資訊清單和圖示，網路上的頁面不能再把它們指向這台 Mac 或它所在網路裡的裝置。感謝 [Lakeland97](https://github.com/Lakeland97)。([#886](https://github.com/ZigaoWang/zigzag/issues/886))
- 移除設定檔後，現在也會把它從 Zigzag 為更新保留的備份中清除。如果其中某個備份無法更改，移除會維持待完成狀態，Zigzag 會在下次啟動時再試。以前，該設定檔的頁面和瀏覽記錄可能會留在這些備份裡。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#842](https://github.com/ZigaoWang/zigzag/issues/842))
- 從 Safari 輸出的 zip 讀入資料時，不再使用另外的解壓縮工具。Zigzag 會自己解壓縮，並拒絕包含連結、資料夾以外的檔案，或內容遠超過一份輸出的 zip，所以有問題的 zip 不會塞滿磁碟，也讀不到別處的檔案。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#824](https://github.com/ZigaoWang/zigzag/issues/824))
- 回復含有損壞項目的 Zigzag 備份時，現在會回復其餘所有內容，並說明有些項目被略過了。以前，只要有一個壞項目，整個備份就讀不出來。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#838](https://github.com/ZigaoWang/zigzag/issues/838))
- 擷取元素現在會像擷取整頁一樣，把元素限制在四十個畫面以內，所以有超大元素的頁面不會再讓 Zigzag 卡住或耗盡記憶體。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#827](https://github.com/ZigaoWang/zigzag/issues/827))
- 從私密視窗打開的瀏覽記錄現在會在一般視窗中打開，和書籤、封存、設定一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#859](https://github.com/ZigaoWang/zigzag/issues/859))
- 在瀏覽記錄、書籤和封存頁面上，包含 %TITLE% 這類預留位置的名稱或標籤現在會照原樣顯示。以前，Zigzag 可能會在那裡放入頁面的一部分。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#907](https://github.com/ZigaoWang/zigzag/issues/907))
- 還原備份時，空間圖片和圖示現在會像網站圖示一樣，在沙盒化的圖片輔助程式中讀取，絕不在 Zigzag 本身中讀取。輔助程式不讀取的圖片會被略過，匯入視窗會說明有些項目被跳過了。一個備份最多還原 500 張空間圖片（每張不超過 32 MB）和 5,000 個圖示（每個不超過 1 MB）。 ([#823](https://github.com/ZigaoWang/zigzag/issues/823))
- 超過 512 MB 的 .xpi 檔案現在會在讀取前被拒絕，和 .crx 檔案一樣；安裝延伸功能時也不再在記憶體中保留整個套件的額外副本，也不會在解壓縮前就按套件內檔案聲稱的大小預留空間。 ([#831](https://github.com/ZigaoWang/zigzag/issues/831))
- 離開全螢幕後，網頁不能再自己回到全螢幕，也不能反覆切換：和 Chrome、Safari 一樣，每次點按或按鍵只讓網頁進入一次全螢幕。([#943](https://github.com/ZigaoWang/zigzag/issues/943))
- 釘選的檔案夾層層巢狀幾千層時（還原的備份或同步可能帶來這種情況），Zigzag 在啟動、開啟同步、同步、在側邊欄拖移和匯出資料時不再當掉或卡住。巢狀這麼深的書籤檔案夾也能正常開啟和匯出。 ([#941](https://github.com/ZigaoWang/zigzag/issues/941))
- 在全螢幕（⌃⌘F）的視窗裡，按 Esc 關閉網站自己的選單（例如 Reddit 的）時，視窗不再同時離開全螢幕，與 Safari 和 Chrome 一致。佔滿螢幕的影片或頁面仍可按 Esc 離開。感謝 [Lakeland97](https://github.com/Lakeland97)。([#942](https://github.com/ZigaoWang/zigzag/issues/942))
- 在更新率高於 60 Hz 的螢幕上，仍以螢幕完整更新率繪製、卻對點按反應很慢的網頁（例如 160 Hz 螢幕上 YouTube 的影片頁），現在點幾下或按幾下鍵後會被限制在 60 fps 左右，播放、暫停和進度列能立刻回應。之前 Zigzag 只看網頁繪製得多頻繁，這類網頁從來不顯得慢。限制後反應並沒有變快的網頁會回到完整更新率。 感謝 [Dream-zhc](https://github.com/Dream-zhc) 的回報。 ([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- 從 Arc 匯入時，如果讀不了它的瀏覽記錄，現在會說出來，並提供「再試一次」。以前不會帶過來任何瀏覽記錄，也不提示。
- iCloud 儲存空間滿了時，設定裡現在會一直顯示儲存空間已滿。以前可能會變成「無法連線 iCloud」，讓人去查網路而不是儲存空間。
- 在從螢幕邊緣拉出的側邊欄裡，影片正在子母畫面播放的分頁，不會再把頁面拉到側邊欄旁邊。以前拉過去會讓頁面和浮動的影片一起壞掉，要把兩者都關掉重開才行。 感謝 [Lakeland97](https://github.com/Lakeland97) 的回報。 ([#985](https://github.com/ZigaoWang/zigzag/issues/985))
- 用 Esc 或點按卡片旁邊來關閉從螢幕邊緣拉出的側邊欄時，鍵盤會回到面板出現前在用的 App，而不是把瀏覽器視窗帶到前面。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#988](https://github.com/ZigaoWang/zigzag/issues/988))
- 開啟「雙指捏合以顯示所有分頁」時，在頁面上不使用捏合的部分（例如地圖上的搜尋欄位）捏合，現在會顯示所有分頁。會隨捏合縮放的地圖仍會自己保留捏合。感謝 [Lakeland97](https://github.com/Lakeland97)。([#986](https://github.com/ZigaoWang/zigzag/issues/986))
- 點進從螢幕邊緣拉出的側邊欄旁邊的頁面後，按 ⌘T 會像在側邊欄裡按 ⌘T 一樣，在螢幕上打開指令列，而不是把瀏覽器視窗連同它自己的指令列帶到前面。頁面會收回去。感謝 [Lakeland97](https://github.com/Lakeland97) 的回報。 ([#991](https://github.com/ZigaoWang/zigzag/issues/991))
- 「在 Zigzag Mini 中開啟區塊」現在只顯示選取的部分，不再露出周圍的頁面；頁面移動這部分或自行捲動時，也會讓它保持可見。比視窗高的部分從頂部開始顯示。感謝 [Lakeland97](https://github.com/Lakeland97)。([#784](https://github.com/ZigaoWang/zigzag/issues/784))
- 個人資料的安全 DNS 伺服器連不上時，網頁現在幾秒內就會顯示失敗，不再等約 30 秒；錯誤頁會說明這一點，寫出伺服器名稱，並指向「設定 › 網路」。 ([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 在「設定 › 網路」或由擴充功能設定了代理伺服器時，Zigzag 在內建檢視器中開啟的 PDF 現在會透過該代理伺服器取得；個人資料的手動代理伺服器或控制它的擴充功能的代理伺服器現在也用於搜尋建議、即時資料夾、通知圖片、網站搜尋說明和擴充功能安裝，不再從你的真實位址送出。 ([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 設定 › 鍵盤快速鍵 現在會列出 書籤 › 將頁面加入書籤…，可以替它設定快速鍵了；它預設沒有快速鍵，之前沒設定就不會出現在列表中。 ([#1001](https://github.com/ZigaoWang/zigzag/issues/1001))
- PDF 捲動到某些位置時，頁面上的一塊不會再一直模糊、閃爍；停止捲動後，畫面上的內容都會清晰顯示。 ([#1003](https://github.com/ZigaoWang/zigzag/issues/1003))
- 在觸控螢幕上按住側邊欄裡的一列時，選單現在會開在手指旁邊而不是手指下面，手指往遠離選單的方向移動，選單就會關閉並拖起這一列，即使手指剛劃過選單也一樣。之前選單一出現，往下拖動排序時手指就會落到選單上，這一列再也拖不動。 ([#1004](https://github.com/ZigaoWang/zigzag/issues/1004))
- 側邊欄折疊成圖示時，滑到另一個空間放手後，收藏下面的圖示不會再跳動：每個空間滑進來時，收藏下面的分隔線和間距就是停定後的位置。 ([#1005](https://github.com/ZigaoWang/zigzag/issues/1005))
- 1.0 之前加入的 Raindrop.io，彈出視窗不再是一片空白。當時加入的擴充功能現在用和 Chrome 相同的位址存取自己的伺服器，只認 Chrome 版的伺服器也會正常回應。 ([#1011](https://github.com/ZigaoWang/zigzag/issues/1011))
- 側邊欄的我的最愛和列表，以及一些面板和表單，現在使用 Zigzag 自己的細捲軸，而不是系統標準捲軸。 ([#1007](https://github.com/ZigaoWang/zigzag/issues/1007))
- 開啟「從螢幕邊緣拉出側邊欄」後，停在沒有打開的已固定分頁上，現在會像休眠的分頁一樣，在側邊欄旁彈出它的卡片，不會載入頁面。點一下卡片就在那裡載入頁面；「在 Zigzag 中開啟」會在瀏覽器中開啟這個已固定分頁。關掉後分頁保持原樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#1014](https://github.com/ZigaoWang/zigzag/issues/1014))
- 全螢幕時，頁面自己用了 Esc（例如關閉 Reddit 的預覽面板），不再退出全螢幕。頁面的回應可能在放開按鍵之後才到，瀏覽器會把它當成一般的 Esc。 ([#1013](https://github.com/ZigaoWang/zigzag/issues/1013))
- 開啟「從螢幕邊緣拉出側邊欄」後，顯示在側邊欄旁的頁面不再自己把 Zigzag 和瀏覽器視窗帶到最前，例如它的影片要求返回，或它要求確認離開時。只有點擊或你選的操作才會這樣做。 ([#1015](https://github.com/ZigaoWang/zigzag/issues/1015))
- 開啟「從螢幕邊緣拉出側邊欄」後，關閉頁面正顯示在側邊欄旁的標籤頁，頁面現在會收回去；停在標籤頁正在關閉的那一列上，也不會再彈出頁面。以前頁面會一直留著，把已關閉的標籤頁顯示成休眠。 ([#1012](https://github.com/ZigaoWang/zigzag/issues/1012))
- 在 YouTube、Instagram 這類影片頁面上，點擊不會再遺失，點擊之後影片也不會再停頓一下。Zigzag 為忙碌頁面降低影格速率時會把頁面隱藏一瞬間，影片因此暫停，點擊也會遺失。現在正在播放影片的頁面只會在影片停下、離開這個分頁或頁面重新載入時才改變影格速率。頁面中嵌入的影片也一樣。 ([#1019](https://github.com/ZigaoWang/zigzag/issues/1019))
- 在已固定或收藏裡的分割顯示的選單中，每一項現在都作用於你點的那個頁面：「從分割顯示中移除」會移出那個頁面（以前移出的是第一個），「重新命名」「變更圖示」和「將分頁靜音」對每個頁面都可用。收藏的選單現在也有「從分割顯示中移除」和「移到已固定」，「分開分頁」在各處都顯示快速鍵。在方塊的某個頁面上按中鍵，只會卸載那個頁面。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 在收藏上時，指令列現在也和選單列一樣提供「移到分頁」。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 「移到空間」在分頁的選單裡現在和已固定分頁的選單裡名稱相同、位置相同。「移到」子選單沒有了：「將分頁移到新視窗」和「在 Zigzag Mini 中開啟」直接放在分頁的選單裡。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 在分割顯示上時，指令列現在和選單列一樣顯示「固定分割顯示」和「取消固定分割顯示」。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 現在可以用 ⌘Z 還原「上下堆疊」和「左右並排」，以及「從已固定分頁中分離」和「從收藏中分離」。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 在已固定方塊旁邊打開的分頁，現在在側邊欄裡保留自己的那一列。以前它會從列表裡消失，直到分割顯示結束。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 收藏裡或已固定方塊上的分割顯示，現在和它的列一樣，每個頁面各有一個 ×：指向哪個頁面，它的 × 就只卸載那個頁面。以前會卸載所有頁面。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 側邊欄收合成圖示時，收藏裡或已固定方塊上的分割顯示現在會像分頁的分割顯示一樣，把頁面上下疊放；把頁面拖到方塊上時，會反白它將要放入的上半部或下半部。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 一次拖到收藏上的多列，現在按一次 ⌘Z 就能還原。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 移除已固定分頁或收藏後按 ⌘Z，現在會把它原本打開的頁面也照原樣重新打開。以前它回來時頁面是關著的。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 把頁面拖到另一個個人資料的空間裡的分頁、已固定分頁或收藏的中間時，現在會先詢問，和「移到空間」一樣，因為頁面會在那裡重新載入。以前不詢問就直接移過去了。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 「檔案 › 匯出你的資料…」匯出的書籤檔案，現在不再包含其他瀏覽器打不開的頁面：設定、瀏覽記錄等 Zigzag 自己的頁面，以及已固定的新分頁。 ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 在觸控螢幕上，書籤列裡的書籤和網址列裡的延伸功能按鈕現在和按住側邊欄裡的一列一樣：會抬起來，選單開在手指旁邊，往遠離選單的方向移動就能拖動，滑到選單上就能選擇。之前書籤不能用手指拖動，還會在手指下面跳出另一個選單，延伸功能按鈕的選單則打不開。 ([#1006](https://github.com/ZigaoWang/zigzag/issues/1006))
- 喚醒的分頁、重新打開後恢復的分頁和剛打開的分頁，載入時不再顯示一整頁白畫面。頁面畫出來之前會先顯示它上次的畫面，沒有的話就顯示空間自己的顏色，淺色深色都一樣。打不開的頁面，例如「此連線不是私人連線」或網站太久沒回應，現在也鋪在空間的顏色上，是 Zigzag 自己的樣子，按鈕和之前一樣。 ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))
- 側邊欄裡的「新增分頁」、空的網址列和其他空間的圓點，在任何空間顏色上都更清楚了。 ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))
- 在 Instagram 上，從動態打開的 Reels 暫停和播放不再比點擊慢半拍。暫停影片後 Zigzag 可能會改變頁面的影格速率，為此把頁面隱藏一瞬間，剛好撞上你的下一次點擊。現在播放過影片或聲音的頁面會一直保持影格速率，直到你離開這個分頁或頁面重新載入，不管影片放在頁面的哪裡。 ([#1019](https://github.com/ZigaoWang/zigzag/issues/1019))
- 「在 Zigzag Mini 中開啟區塊」現在只顯示你選的部分，排版和在頁面上一樣。縮放 Mini 或調整視窗大小時，它會等比縮放、形狀不變，捲動也只在它裡面進行，側邊欄裡的部分也能選了。感謝 [Lakeland97](https://github.com/Lakeland97)。([#998](https://github.com/ZigaoWang/zigzag/issues/998))
- 側邊欄摺疊成圖示時，在頁面上變寬的那一欄旁邊，頁面現在總會被裁到它的邊上，點了分頁或在空間之間滑動後也一樣；欄收回去後，點過的分頁也不會再把 × 留在頁面上。那裡的分割顯示每個頁面單獨佔一列，帶著自己的圖示。頁面還在載入或無法載入時，這一欄會有一條細邊和淡淡的陰影；頁面上方有開發者模式的工具列時，視窗按鈕也還留在欄裡。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 側邊欄摺疊成圖示時，就算 Zigzag 沒收到邊緣點按、選單或捲動結束的訊息，指標離開後那一欄也不會再一直寬著蓋在頁面上，也不會再變不寬。指標不在的地方也不會再一直亮著。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 側邊欄裡只有你正在看的頁面看起來是選取的。只是已載入的收藏和固定分頁，現在到處都是同一種淡淡的底色，在任何顏色和玻璃上都比選取的卡片淡得多，以前兩者幾乎一樣。 ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 只在使用麥克風或相機的頁面（例如帶音量指示的錄音網站），在沒有播放任何內容時，不再偶爾出現「正在播放」卡片。 ([#1041](https://github.com/ZigaoWang/zigzag/issues/1041))
- 在從螢幕邊緣拉出側邊欄時，停在影片正在子母畫面播放的分頁上，現在會像休眠的分頁一樣彈出它的卡片，影片繼續播放。以前什麼都不會出現。點一下卡片會先結束子母畫面，再在那裡顯示頁面；收起後，頁面會回到它的分頁，子母畫面也可以再次開始。全螢幕的頁面仍會留在瀏覽器視窗裡。感謝 [Lakeland97](https://github.com/Lakeland97)。([#1017](https://github.com/ZigaoWang/zigzag/issues/1017))
- 在從螢幕邊緣拉出側邊欄時，點一下已固定分頁或收藏方塊上的 ×，或用滑鼠中鍵點方塊，現在會關閉它的頁面，和視窗裡的側邊欄一樣。以前沒有任何反應。感謝 [Lakeland97](https://github.com/Lakeland97) 的回報。 ([#1031](https://github.com/ZigaoWang/zigzag/issues/1031))
- 在從螢幕邊緣拉出側邊欄時，停在背景開啟、還沒看過的分頁上，不會再讓 YouTube 之類的影片自動播放。現在會彈出它的卡片，點一下卡片才顯示頁面。感謝 [Lakeland97](https://github.com/Lakeland97) 的回報。 ([#1032](https://github.com/ZigaoWang/zigzag/issues/1032))
- 網站沒有說明檔案大小時，下載面板現在也會持續顯示已下載多少，不再一直停在 0 位元組直到結束；這樣的下載也可以暫停。感謝 [danmdominguez](https://github.com/danmdominguez)。([#1040](https://github.com/ZigaoWang/zigzag/issues/1040))
- 開啟「Dock 圖示跟隨空間」後，下載完成時圖示會保持空間的顏色，不再變回普通圖示；啟動時恢復多個視窗，圖示會直接用最前面視窗的顏色。感謝 [Lakeland97](https://github.com/Lakeland97)。([#1034](https://github.com/ZigaoWang/zigzag/issues/1034))
- 在休眠後喚醒、重新打開後恢復或複製出來的分頁裡，Reddit 上的前進和後退會顯示你要前往的頁面。以前網址變了，舊頁面卻一直留著，要重新載入才行，因為 macOS 不會把這一步告訴這樣的頁面。現在如果頁面一秒內什麼都沒畫，Zigzag 會載入它，瀏覽記錄不變。 ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- 分頁不會再停在錯誤的頁面名稱上。以前在同一個網站的頁面之間滑動後，分頁可能一直顯示你離開那個頁面時的名稱；沒有標題的頁面則會留著上一個頁面的名稱。現在會顯示頁面目前的名稱，沒有的話就用檔案名稱或網站名稱。 ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- 在沒有收藏的空間裡，拖動側邊欄的分頁不再閃爍。以前在已固定方塊的邊緣附近，或網址正下方，第一個收藏的位置每動一下就打開又關上，把下面的內容推上推下。現在它只在方塊上方打開，而且只在指標停在那裡時打開。感謝 [farfromrefug](https://github.com/farfromrefug)。 ([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- 打開「已固定分頁顯示為方塊」時，拖到已固定的列之間的分頁、收藏或檔案夾裡的頁面，會在線條顯示的位置成為一列，不再跳到方塊裡。放在列或方塊中間的左側時，也會按那一列或那個方塊的樣子合在一起。感謝 [farfromrefug](https://github.com/farfromrefug)。 ([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- 在 Beta 版中，「輔助說明 › Zigzag 新功能」現在和更新視窗一樣，先列出上一個 Beta 版之後的新內容，再顯示這個版本的全部說明。以前只有全部說明。感謝 [Lakeland97](https://github.com/Lakeland97) 的回報。 ([#1000](https://github.com/ZigaoWang/zigzag/issues/1000))
- 還在載入的頁面現在有自己的卡片，用的是空間的顏色，透明玻璃下也不會透出後面的東西。如果要等一會兒，中間會出現網站的圖像和名稱，再過幾秒會顯示「載入時間比平常久」。打不開的頁面也在同一張卡片上。 ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))

## [1.0.1] - 2026-12-20

### 新功能
- 按 ⌘T 或 ⌘L 後，用 ↓ 或 ↑ 移到一條搜尋建議上，它的文字會填進輸入框，按 Return 前可以先改，和 Safari、Chrome、Firefox 一樣。回到最上面一行，或按 Esc，就恢復成你輸入的內容。感謝 [Lakeland97](https://github.com/Lakeland97)。([#749](https://github.com/ZigaoWang/zigzag/issues/749))

### 修正
- 在 ⌃Tab 標籤頁切換器裡，按住 ⌃ 時可以用方向鍵在標籤頁之間移動，和 ⌘Tab 的 App 切換器一樣：← 和 → 移動一張，↑ 和 ↓ 移動一行。以前 macOS 會把 ⌃← 和 ⌃→ 用來切換桌面。([#742](https://github.com/ZigaoWang/zigzag/issues/742))
- Chrome 線上應用程式商店裡延伸功能頁面上方的提示列現在會顯示完整的訊息，例如這個延伸功能已不在商店中。以前較長的訊息會被截斷，視窗窄或語言較長時截得更多。([#774](https://github.com/ZigaoWang/zigzag/issues/774))
- MetaMask 的視窗不再提示背景連線沒有回應。MetaMask 啟動後會把自己用不到的全域物件都藏起來，連 Zigzag 傳訊息給它要用的那個也藏了，所以它的背景一直收不到視窗傳來的訊息。感謝 [ethdev279](https://github.com/ethdev279)。([#741](https://github.com/ZigaoWang/zigzag/issues/741))
- 瀏覽記錄檔案暫時被佔用時（例如另一個 Zigzag 還開著它），瀏覽記錄不再被清空。Zigzag 會等檔案空出來；如果一直被佔用，這次造訪的網頁會保留到結束，已儲存的瀏覽記錄原樣不動。以前會把整個瀏覽記錄當作已損毀移到一旁，從空白重新開始。
- 正在下載、已暫停或中途停下的檔案，會在名稱後加上 .download 儲存，例如 report.pdf.download，下載完才換回原本的名稱。以前中途斷掉的安裝程式或壓縮檔放在「下載項目」裡，看起來跟下載完的一樣。
- 在同一個網站上第二次建議的強密碼（在另一個註冊表單裡，或網站拒絕了第一個之後），現在會和第一個一起儲存。以前 Zigzag 會說無法儲存新密碼，如果你沒拷貝下來，它就可能不見了。感謝 [fatyzzz](https://github.com/fatyzzz)。([#750](https://github.com/ZigaoWang/zigzag/pull/750))
- Zigzag 在前景閒著時，不再每秒醒來好幾次檢查自己有沒有卡住。現在它只在有事要做時檢查，卡住一秒或更久仍會像以前一樣記下來。感謝 [fatyzzz](https://github.com/fatyzzz)。([#751](https://github.com/ZigaoWang/zigzag/pull/751))
- 影片在小播放器裡時，它的網頁只在影片播放、網頁可見時才告訴 Zigzag 影片播到哪了；小播放器收進側邊欄時完全不告訴。以前即使影片暫停、網頁看不見或小播放器收起，它也每秒告訴四次。感謝 [fatyzzz](https://github.com/fatyzzz)。([#752](https://github.com/ZigaoWang/zigzag/pull/752))
- 每五分鐘的儲存現在只儲存上次儲存後 Cookie 有變化的個人資料裡那些結束時會消失的登入。以前即使什麼都沒變，每次都會讀寫所有開啟的個人資料的 Cookie。感謝 [fatyzzz](https://github.com/fatyzzz)。([#753](https://github.com/ZigaoWang/zigzag/pull/753))
- 開啟「深色網頁」時，開很多分頁佔用的 Mac 記憶體更少了。Zigzag 現在讓所有分頁共用一份深色外觀的引擎。以前每個分頁各有一份。感謝 [fatyzzz](https://github.com/fatyzzz)。([#754](https://github.com/ZigaoWang/zigzag/pull/754))
- 資料庫檔案裡同一個收藏出現兩次時（合併的 iCloud 副本或回復的備份可能會這樣），Zigzag 又能開啟了，並保留第一個。以前它每次啟動都會結束。感謝 [fatyzzz](https://github.com/fatyzzz)。([#755](https://github.com/ZigaoWang/zigzag/pull/755))
- 儲存的設定裡同一個固定的延伸功能出現兩次時（來自舊版本或匯入），Zigzag 不再結束。這個延伸功能現在只顯示一個按鈕。以前切換到下一個分頁時就會當掉。感謝 [fatyzzz](https://github.com/fatyzzz)。([#756](https://github.com/ZigaoWang/zigzag/pull/756))
- 從損壞的 Firefox 個人資料匯入密碼時，Zigzag 不再結束或卡住。以前讀取損壞的金鑰檔案或已儲存密碼檔案時可能會讓 Zigzag 當掉；現在它會在損壞的地方停下。感謝 [fatyzzz](https://github.com/fatyzzz)。([#757](https://github.com/ZigaoWang/zigzag/pull/757))
- 書籤很多時，在指令列裡輸入或在書籤網頁搜尋更跟手了。以前每輸入一個字，Zigzag 都會把所有書籤拷貝一遍，即使只顯示前幾個。感謝 [fatyzzz](https://github.com/fatyzzz)。([#758](https://github.com/ZigaoWang/zigzag/pull/758))
- 在網址列輸入時，不再每按一個鍵都從設定裡重新讀取所有網站搜尋。以前每次按鍵 Zigzag 要解碼好幾遍；現在它會記住，只在你改了某一項時才重新讀取。感謝 [fatyzzz](https://github.com/fatyzzz)。([#759](https://github.com/ZigaoWang/zigzag/pull/759))
- 在長網頁上用搜尋列輸入時，不再每打一個字就卡一下。以前為了標出相符項目，每打一個字都要把整個網頁重新讀一遍；現在只讀一次，網頁變了才重新讀。感謝 [fatyzzz](https://github.com/fatyzzz)。([#760](https://github.com/ZigaoWang/zigzag/pull/760))
- 在側邊欄裡一次選取很多分頁（例如用 ⌘A 全選）不再拖慢側邊欄。以前每個選取的列都要在整個列表裡重新找自己，分頁一多，每次選取和列表的每次變化都會更慢。感謝 [fatyzzz](https://github.com/fatyzzz)。([#761](https://github.com/ZigaoWang/zigzag/pull/761))
- 沒有分頁在等你回答問題時，Zigzag 每次排版視窗做的事更少了，分頁很多的視窗也更流暢。以前即使沒有要顯示的，每次排版也要查看每個分頁的所有窗格。感謝 [fatyzzz](https://github.com/fatyzzz)。([#762](https://github.com/ZigaoWang/zigzag/pull/762))
- 大型 PDF 讓 Zigzag 的 PDF 檢視器出錯或開啟太久時，Zigzag 不再卡住一秒或更久。以前它會在視窗等待時讀完整個檔案來記住它；現在改在背景讀取。感謝 [fatyzzz](https://github.com/fatyzzz)。([#763](https://github.com/ZigaoWang/zigzag/pull/763))
- 使用會讀取書籤的延伸功能（例如書籤管理工具）時，即使有幾千個書籤，加入、移動或重新命名書籤也不再讓 Zigzag 停頓。以前為了告訴延伸功能哪裡變了，每個書籤都要把所有書籤再過一遍。感謝 [fatyzzz](https://github.com/fatyzzz)。([#764](https://github.com/ZigaoWang/zigzag/pull/764))
- 瀏覽記錄很長時，打開「瀏覽記錄」選單不再讓 Zigzag 卡一下。以前每次打開選單都在主執行緒上整理這一週的造訪記錄；現在改在背景進行，視窗照常可用。感謝 [fatyzzz](https://github.com/fatyzzz)。([#765](https://github.com/ZigaoWang/zigzag/pull/765))
- 在有很多固定網頁和資料夾的空間裡（例如從 Arc 大量匯入後），固定、移動或移除固定網頁不再讓 Zigzag 停頓片刻，啟動時空間也開得更快。以前每次變更都要拿每個網頁和每個資料夾逐一比對。感謝 [fatyzzz](https://github.com/fatyzzz)。([#766](https://github.com/ZigaoWang/zigzag/pull/766))
- 開著很多分頁時，在指令列裡輸入更跟手了。以前為了找已經開著你輸入內容的分頁，每按一個鍵都要重新讀取所有開啟分頁的網址；現在只在某個分頁的網頁變了以後才重新讀它的。感謝 [fatyzzz](https://github.com/fatyzzz)。([#767](https://github.com/ZigaoWang/zigzag/pull/767))
- 開著幾百個分頁時，側邊欄重繪不再停頓。以前每畫一列都要把所有分頁找一遍，等待時間隨分頁數量的平方增加。感謝 [fatyzzz](https://github.com/fatyzzz)。([#768](https://github.com/ZigaoWang/zigzag/pull/768))
- 在沒在看的分頁裡，已翻譯的網頁不再持續翻譯它新增或更動的文字（例如即時動態）。期間新來的內容會在你回到這個分頁時翻譯。以前內容一直在變的網頁會讓翻譯在背景一直執行。感謝 [fatyzzz](https://github.com/fatyzzz)。([#769](https://github.com/ZigaoWang/zigzag/pull/769))
- 關閉了在網頁間輕掃（在 Zigzag 設定或 Mac 設定裡）時，Zigzag 不再在你捲動、點一下或載入網頁後為上一頁或下一頁的輕掃替網頁拍照。以前即使輕掃永遠不會顯示，它也一直在拍。重新開啟輕掃後，拍照會馬上恢復。感謝 [fatyzzz](https://github.com/fatyzzz)。([#770](https://github.com/ZigaoWang/zigzag/pull/770))
- 開著很多分頁時，Zigzag 不再在分頁開著的整段時間裡，把每個分頁網頁的全尺寸畫面留在記憶體裡。你最近離開的那些分頁會把畫面留著隨時可用，最多約 12 個畫面；更早的只留一份壓縮的副本，回到這樣的分頁時，網頁出來前會先短暫顯示網頁的顏色。以前在 Retina 顯示器上，看過的每個分頁約佔 16 MB，一百個分頁的畫面就超過 1.5 GB。感謝 [fatyzzz](https://github.com/fatyzzz)。([#772](https://github.com/ZigaoWang/zigzag/issues/772))
- 在網址列、命令列、尋找列或重新命名時輸入過之後，在頁面上按 ⌘Z 不會再讓 Zigzag 結束。離開輸入框後，它的輸入會從視窗的還原中移除，⌘Z 會像以前一樣還原你在側邊欄的上一次變更。以前它可能會把舊的輸入重新套用到已經改變的文字上，導致當機。 ([#786](https://github.com/ZigaoWang/zigzag/issues/786))
- ZeroOmega（Proxy SwitchyOmega 3）在重新啟動 Zigzag 後不再遺失代理設定。它新增的一個選單項目寫了 ftp:// 頁面，WebKit 不接受，這個錯誤讓 ZeroOmega 把設定重設了。現在 Zigzag 會去掉 WebKit 不接受的規則再建立選單項目，對所有延伸功能都有效，以前只對 Firefox 附加元件有效。感謝 [chiimagnus](https://github.com/chiimagnus)。([#788](https://github.com/ZigaoWang/zigzag/issues/788))
- 首次 iCloud 同步時，iCloud 裡已有的資料夾和這台 Mac 上同一位置同名的另一個資料夾不會再被混在一起：兩個都會保留，iCloud 裡的那個保持 iCloud 中的樣子，每次結果都一樣。([#962](https://github.com/ZigaoWang/zigzag/issues/962))
- 選單開著停一下再選「在新分頁中開啟影像」或「在新分頁中開啟影片」，也能開啟分頁了，例如 Outlook 裡的聯絡人照片。之前被彈出式視窗阻擋擋住了。 ([#968](https://github.com/ZigaoWang/zigzag/issues/968))
- 從 Arc 匯入時，在 Arc 裡名稱為空的已固定分頁現在會用頁面自己的標題。以前匯入後沒有名稱。
- 再次從 Arc 匯入時，Arc 裡兩個同名的空間現在會各自合併到自己的空間。以前兩個都合併到第一個，第二個的已固定分頁也被加到了那裡。
- 匯入很大的 Arc 資料時，讀取 Arc 的側邊欄不再讓 Zigzag 卡住：現在會先在背景讀取這個檔案。
- 從裝了但從沒登入過的 Arc 匯入時，現在會說 Arc 尚未在這台 Mac 上儲存任何空間，請先開啟 Arc 並登入，而不是只說讀不了它的空間。

## [1.0.0] - 2026-12-12

檔案可在分頁中打開，從 Markdown 和程式碼到 Word 和 Pages 文件，密碼鑰匙也會顯示在登入欄位下方。書籤自成一個書籤庫，還有可選的書籤列；網站搜尋會記住你搜尋過的網站。與 iCloud 同步現在可以包括開啟的分頁和延伸功能，AI 應用程式可以只取得你交給它們的分頁。小播放器可以停靠到側邊欄，切換分頁不再等待頁面繪製，滑動、網站控制、設定和 Zigzag 的各個面板更沉穩，處處對齊。

### 新功能
- 「開啟」的檔案類型可以把檔案保留在暫存檔案中：那是系統暫存檔案夾裡 Zigzag 自己的檔案夾，macOS 會清空它。下載資料夾會依「將下載儲存到」保留檔案，「其他資料夾」則儲存到規則自己的檔案夾。仍在下載的檔案可以在下載面板中點一下，完成後開啟。感謝 [Lakeland97](https://github.com/Lakeland97)。([#612](https://github.com/ZigaoWang/zigzag/issues/612))
- 在「網站設定」中阻擋某項權限後，現在會立即作用於這個網站已開啟的網頁，無需重新載入：相機和麥克風會停止，位置會停止更新，WebRTC 通話會關閉，通知也會移除。重新允許位置後，已開啟的網頁也能直接使用；剛允許的權限會用一行提示告訴你在哪裡更改。感謝 [Lakeland97](https://github.com/Lakeland97)。([#545](https://github.com/ZigaoWang/zigzag/issues/545))
- WebRTC 現在和其他權限一樣詢問，提供「不允許」「允許」和「記住」，它在「網站設定」中的一行也有「詢問」「允許」和「阻擋」。不勾選「記住」而允許時，只對那個分頁有效。感謝 [Lakeland97](https://github.com/Lakeland97)。([#545](https://github.com/ZigaoWang/zigzag/issues/545))
- 網址列會為網頁正在使用的每個裝置（相機和麥克風）各顯示一個按鈕：按一下可以在不結束通話的情況下將它靜音或重新開啟，按右鍵可以停止它或為網站記住選擇。網頁正在使用其中任一個的分頁，會在標題後面顯示一個橘色圓點。感謝 [Lakeland97](https://github.com/Lakeland97)。([#557](https://github.com/ZigaoWang/zigzag/issues/557))
- 網站提供上一個和下一個時，小播放器會顯示「上一部影片」和「下一部影片」，就像 YouTube 播放清單那樣，不用回到網頁就能接著看。([#565](https://github.com/ZigaoWang/zigzag/issues/565))
- Markdown 檔案會像網頁一樣在分頁中以排版好的樣式開啟：可以是你 Mac 上的 .md 檔案，也可以是網站以 Markdown 傳送、或在 .md 網址以純文字傳送的檔案。表格、待辦清單和程式碼的顯示和 GitHub 上一樣，檔案旁邊的連結和圖片都能用，點按頂部的「原始文字」會顯示純文字。分割顯示、尋找、縮放、列印和閱讀器都可以使用，檔案裡的任何內容都無法執行。([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- Word、Excel、PowerPoint、Pages、Numbers、Keynote 和 RTF 文件會以唯讀方式在分頁中開啟，使用 macOS 內建的快速查看，頂部顯示檔名、「在 App 中開啟」，以及「在 Finder 中顯示」或「下載」。來自網站的文件會帶著你的登入狀態取得並直接顯示，不必先存到「下載項目」；以附件傳送的文件仍和以前一樣下載。Mac 上的資料夾會顯示為清爽的檔案列表，點按欄位標題即可依名稱、種類、大小或日期排序，隱藏檔案可透過「顯示隱藏檔案」查看；點按檔案就會在分頁中開啟。([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 文字、程式碼、JSON 和 CSV 檔案現在也會像網頁一樣在分頁中開啟。程式碼和純文字會顯示行號，常用語言會有淡淡的配色，還有「自動換行」開關；JSON 會顯示成可以收合的樹狀結構，CSV 和 TSV 會顯示成表格，捲動時標題列會留在頂端。點按頂端的「原始」會依原樣顯示檔案。網站傳送的純文字、JSON 和 CSV 也會這樣開啟，以下載方式傳送的檔案仍會下載。([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 和 Safari 一樣，在支援通行密鑰的網站上，Mac 上儲存的通行密鑰會顯示在登入框下方：選一個，用 Touch ID 登入。只有當你在那裡選擇「使用儲存的通行密鑰」，或在「設定 › 密碼」中點按「允許」時，Zigzag 才會向 macOS 要求取用權限，之後它會列在「系統設定 › 隱私權與安全性」中，你可以在那裡更改。([#559](https://github.com/ZigaoWang/zigzag/issues/559))
- 「設定 › 搜尋」中的「網站搜尋」列出可以在網址列輸入關鍵字後按下 Tab 鍵搜尋的網站，例如 yt 搜尋 YouTube，而且會記住你搜尋過的網站：在網站自己的搜尋框裡搜尋一次，之後在網址列輸入它的名稱再按 Tab 鍵，就會在這個網站裡搜尋。點按任意網站，包括 Zigzag 內建的，即可編輯或關閉；每個網站的編輯表單和右鍵選單裡都有「刪除」，刪除的內建網站可以用「內建」下的「還原 Zigzag 內建的網站」找回。要加入網站，在網站上隨意搜尋點什麼，然後貼上結果頁的網址。私密視窗裡不會記住任何網站；你的網站會和其他設定一起同步和備份。 ([#583](https://github.com/ZigaoWang/zigzag/issues/583), [#710](https://github.com/ZigaoWang/zigzag/issues/710))
- 「設定 › 一般 › 與 iCloud 同步」下新增「同步詳細資訊」：依種類列出 iCloud 中的內容、上次同步的時間、等待傳送的更改數量、iCloud 拒絕的更改，以及「立即同步」。「輔助說明 › 報告問題」的末尾附上最近 200 步同步記錄，帶有時間和記錄種類，從不包含網址或標題。
- 在「設定」›「一般」的「與 iCloud 同步」下，可以用各自的開關選擇同步什麼：和以前一樣的空間和已固定分頁、收藏和設定，現在還有開啟的分頁和延伸功能。開啟「開啟的分頁」後，每個空間在你所有的 Mac 上都有相同的分頁，你關閉的分頁會在所有地方關閉。開啟「延伸功能」後，你新增的延伸功能會在其他 Mac 上建議新增，但不經你同意絕不會新增。兩者一開始都是關閉的。 ([#595](https://github.com/ZigaoWang/zigzag/issues/595))
- 延伸功能可以在個別網站上關閉，在其他網站上照常開啟。選擇「在所有網站上」或「點一下時」時，「設定 › 延伸功能」會列出它的「排除的網站」，網址旁的「網站存取權限」選單也能把它在目前網站上關閉。網站包含它的子網域，所以 youtube.com 也包含 music.youtube.com；從高耗電提醒中關閉過的網站也會列在這裡。感謝 [Lakeland97](https://github.com/Lakeland97)。([#603](https://github.com/ZigaoWang/zigzag/issues/603), [#610](https://github.com/ZigaoWang/zigzag/pull/610))
- 「設定 › 延伸功能」裡的「來自這台 Mac 上的 App」現在也會列出 App 自帶的 Safari 網頁延伸功能，例如 StopTheMadness Pro 裡的那個，和它們的 Chrome 延伸功能放在一起，每一項都寫明是給哪個瀏覽器用的、來自哪個 App。Safari 延伸功能直接在 App 裡讀取，從不複製，所以 App 更新時它也會跟著更新；需要 Safari 本身的部分可能無法使用。感謝 [Lakeland97](https://github.com/Lakeland97)。([#604](https://github.com/ZigaoWang/zigzag/issues/604), [#605](https://github.com/ZigaoWang/zigzag/pull/605))
- AI App 在背景工作時，側邊欄底部的空間切換器末尾會出現它們空間的指標按鍵。按一下它，或從你的最後一個空間繼續滑動，它們的視窗就會出現在你的視窗的位置。關閉它們的視窗只會隱藏它，現在也會這樣寫明：它的關閉按鈕和「檔案 › 關閉視窗」顯示為「隱藏」，它們的分頁會保留。 ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- AI App 可以只拿到你交給它們的分頁。在「設定 › 自動化」的「AI App 可以使用」中選擇「僅限你交給它們的分頁」，然後從側邊欄中分頁的選單或命令列交出分頁。App 只能看到這些分頁和它們在背景開啟的分頁；交出的分頁標題後會顯示一個小小的指標標記，按一下它，或按一下頁面上方橫條中的「收回」，它就重新只屬於你。 ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- AI App 在自己的視窗中工作時，可以要求使用你在某個網站的登入狀態。Zigzag 會顯示一張寫明 App 和網站的卡片，只有在你按下「允許」後，才會把該網站的 Cookie 從你選擇的個人資料複製到 AI Apps 個人資料：絕不包括密碼、通行金鑰或其他網站，App 也永遠看不到 Cookie。「設定 › 自動化」會列出你交出的登入狀態，每項都可以「收回」。 ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- 檔案轉交規則可以在其表單的「轉交檔案儲存到」中，把檔案放在「暫存檔案」裡，那是 macOS 會清除的暫存檔案夾。每條規則一開始都是下載資料夾，照舊儲存。轉交後的列會在下載面板中說明檔案去了哪裡，未能轉交的檔案會移到「下載」檔案夾。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#589](https://github.com/ZigaoWang/zigzag/issues/589))
- 「取得延伸功能」現在也會打開 Apple 精選的 Safari 延伸功能列表，在選單裡排在 Firefox 附加元件之後的第三項。它會在標籤頁中打開你所在地區的 App Store，從那裡安裝的 Safari 延伸功能會出現在「設定 › 延伸功能」的「來自這台 Mac 上的 App」中。 ([#634](https://github.com/ZigaoWang/zigzag/issues/634))
- 「設定」›「延伸功能」裡的「從檔案安裝…」現在也能安裝 Chrome 延伸功能的 .crx 檔案，例如自己封裝的延伸功能或舊版本，裝好後 Zigzag 不會從 Chrome 線上應用程式商店更新它。 ([#665](https://github.com/ZigaoWang/zigzag/issues/665))
- 與固定分頁分開的書籤：書籤選單、分頁的右鍵選單或指令列裡的「將頁面加入書籤…」可以留住頁面，書籤 › 顯示書籤（⌥⌘B）可在資料夾中整理，可選的書籤列顯示在頁面上方（⇧⌘B），檔案 › 從其他瀏覽器匯入… 現在會把其他瀏覽器的書籤匯入到書籤，而不是一個固定分頁的空間，Arc 的空間和固定分頁仍和以前一樣匯入；延伸功能的書籤 API 也改用書籤。([#630](https://github.com/ZigaoWang/zigzag/issues/630))
- AI App 在你允許後可以把 Mac 上的檔案上傳到網頁，Zigzag 會先在分頁上詢問，寫明是哪個 App、哪個網站和每個檔案。 ([#666](https://github.com/ZigaoWang/zigzag/issues/666))
- 轉交連結或檔案的規則現在會在下載面板裡留下一列，用規則自己的話說明它去了哪裡，重新開啟 Zigzag 後這一列也還在；連結的那一列沒有可以打開的東西。轉交完成時，下載按鈕的圓環會閃一下；如果 Zigzag 在其他 App 後面，Dock 圖示會跳一下。感謝 [Lakeland97](https://github.com/Lakeland97)。([#677](https://github.com/ZigaoWang/zigzag/issues/677))
- 「輔助說明」›「報告問題」新增「在 GitHub 上報告」，會在分頁中開啟只填好版本和 Mac 機型的新議題，並顯示支援電子郵件地址和「複製」按鈕，方便郵件連結在其他瀏覽器的網頁郵件中開啟時使用。截圖或影片可以拖進電子郵件或議題，報告也一樣。「輔助說明」›「GitHub 上的 Zigzag」會在 Zigzag 分頁中開啟，「關於 Zigzag」中「原始碼」一列顯示「在 GitHub 上加星號」。 ([#684](https://github.com/ZigaoWang/zigzag/issues/684))
- 啟動後打開第一個標籤頁時，Zigzag 不再卡一下：深色頁面用的網站修正會在啟動時於背景讀取。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 設定 › 分頁新增「滑鼠滾輪平滑捲動」：滾輪每轉一格只捲動一半的距離，並像 Firefox 那樣平滑滑過去；指標下的區域和自己處理滾輪的網站照常運作。不影響觸控板和巧控滑鼠，預設關閉。感謝 [farfromrefug](https://github.com/farfromrefug)。([#618](https://github.com/ZigaoWang/zigzag/issues/618))
- Google Drive 和 Gmail 現在也可以在網址列直接搜尋了：輸入 drive 或 gmail 後按 Tab 鍵，就能搜尋你的檔案或郵件。感謝 [marjorie-lixo](https://github.com/marjorie-lixo)。([#710](https://github.com/ZigaoWang/zigzag/issues/710))
- 「設定 › 外觀」新增「深色 PDF 中的圖片」：在 PDF 的深色頁面上，圖片可以「調暗」或以「灰階」顯示，夜裡明亮的圖片不再刺眼。在你選擇之前，圖片保持原樣。 ([#673](https://github.com/ZigaoWang/zigzag/issues/673))
- 將指標停在側邊欄裡摺疊的資料夾上，旁邊會出現一個面板，列出資料夾裡的分頁。按一下即可打開，資料夾維持摺疊。超過 8 個分頁的資料夾，面板頂端有篩選欄位：按一下篩選欄位再輸入，就能依名稱或網址篩選，再用方向鍵和 Return 選擇。 ([#671](https://github.com/ZigaoWang/zigzag/issues/671))
- 小播放器可以停靠到側邊欄。按一下小播放器或正在播放那一列上的「停靠到側邊欄」，或是在「設定 › 分頁 › 小播放器」裡選「在側邊欄中」，影片就停在這一列的正上方，不擋網頁。再按一次這個按鈕，它就重新浮起來；按它的「最小化」按鈕，影片會收進這一列。側邊欄隱藏時它浮在外面，側邊欄顯示後回到原位。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 打開「設定 › 分頁 › Vim 按鍵」後，⌃J 和 ⌃K 在 Zigzag Mini 的指令列、⌃⌘N 打開的指令列，以及從螢幕邊緣拉出的側邊欄裡新分頁的指令列中，也能在列表裡移動。以前只有瀏覽器視窗的指令列認它們。感謝 [Laughing0900](https://github.com/Laughing0900)。([#717](https://github.com/ZigaoWang/zigzag/issues/717))
- 網站設定和「設定 › 隱私 › 網站」的「使用者代理」選單裡新增「Safari（最新）」：對拒絕舊版本的網站，告訴它是最新的 Safari；Mac 上的 Safari 較新時，就用那個版本。Zigzag 告訴 Slack 是另一個 Safari 時，現在用的是最新的 Safari，不再固定為 Safari 26。感謝 [Lakeland97](https://github.com/Lakeland97)。([#719](https://github.com/ZigaoWang/zigzag/issues/719))
- 網站用一個說瀏覽器太舊或不受支援的頁面拒絕 Zigzag 時，會彈出提示說明這一點，並提供「網站設定」，可以在那裡更改使用者代理。感謝 [Lakeland97](https://github.com/Lakeland97)。([#721](https://github.com/ZigaoWang/zigzag/issues/721))
- 設定 › 分頁新增「分頁閒置多久後休眠」，可選 15 分鐘到 4 小時，或永不，決定沒看的分頁保持喚醒多久。預設仍是 1 小時；你的 Mac 記憶體不足時，分頁仍會更早休眠。感謝 [xtyrrell](https://github.com/xtyrrell)。([#725](https://github.com/ZigaoWang/zigzag/issues/725))

### 變更
- 現在可以固定任意數量的延伸功能。網址列顯示三個，其餘的收進固定按鈕末端的 » 按鈕裡，每個固定的延伸功能都只需點一下：它會列出這些延伸功能及其圖像和標記，點一個就像點它自己的按鈕一樣打開，其中有延伸功能需要你處理時還會顯示提醒圓點。未固定的延伸功能仍在網站設定裡。固定對所有網站都有效，所以延伸功能選單裡的選項改為「固定到網址列」和「從網址列取消固定」。([#596](https://github.com/ZigaoWang/zigzag/issues/596))
- 翻譯提示改為詢問「要從法文翻譯這個網頁嗎？」，不再只說網頁是什麼語言。
- 「讓 AI App 在背景執行」現在是「設定 › 自動化」中「AI App 可以使用」的三個選項之一：「你的所有分頁」「僅限你交給它們的分頁」或「它們自己的視窗，在背景執行」。原本的設定會保留；第一次開啟 AI App 時從「僅限你交給它們的分頁」開始。 ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- 空間編輯器不再跳來跳去：色輪和「明暗」一直都在，「效果」下面不再摺疊任何選項，暫時用不到的控制項會變淡而不是藏起來。滑桿現在是「明暗」「透明度」和「紋理」，空白頁的圖片有了獨立的「背景」一列，「使用預設顏色」變成最下面的按鈕。
- 「入門」的樣子和 Zigzag 其他地方一致了：卡片用平常的字級和按鍵樣式，始終完整顯示在螢幕上，位於頁面中間，每一步寬度不變，四周邊距一樣寬，圓角跟裡面的按鍵和按鈕貼合。每一步都顯示步驟編號和「跳過」按鈕，旁邊的 × 會先詢問再結束導覽，誤點也不會讓導覽消失：按「繼續」回到這一步，按「結束導覽」就結束。圈出點按位置的圓環四邊間距一致、圓角相同，不再發光，也不再忽明忽暗。
- 網站設定更短了，只顯示最常改的項目：頁面動作排成一列，下面是縮放、廣告阻擋、深色網頁和權限，每個開關只佔一行。網站要求過的權限，例如通知或相機，都在權限頁面裡，權限一列會計入它們。「分頁保持喚醒」「使用者代理」「全螢幕時保留在視窗內」「這台 Mac 上的 App」「開啟於」和相容模式都在面板中的「此網站的更多設定」頁，相容模式對該網站開啟時也會顯示在第一頁。連線狀態是網站名稱下方的一行小字，指標移上去會變亮並出現箭頭；深色網頁的選項是一個小選單，顯示「自動」而不是「跟隨設定」。延伸功能放在最後，已固定的排在前面，位於「延伸功能」標題下，「管理」在標題右端。淺色模式下關閉的開關更容易看清，用手指開啟面板時列會更高，截圖卡片的 × 是圓的，整頁截圖會完全淡入卡片。 ([#384](https://github.com/ZigaoWang/zigzag/issues/384), [#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 在標籤頁中打開的檔案看起來像同一個 Mac App。每種格式頂部都是同一條列：檔案的圖像和名稱、帶 App 圖像的「在某 App 中打開」、「在 Finder 中顯示」，以及適用時的「換行」和「預覽」/「原始」。Word 等文件在「預覽程式」那樣的灰色背景上鋪滿標籤頁，程式碼以 SF Mono 和 Xcode 的配色顯示，換行的行從縮排處開始，CSV 像一張簡潔的 Numbers 表格，側邊欄中檔案的標籤頁顯示它在 Finder 裡的圖像，PDF 也一樣。([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 選單列更簡潔了：「檔案」和「顯示」只留下每天都會用到的項目，瀏覽和整理分頁、空間和分割顯示的項目各有一個子選單，和「開發者」一起放在「顯示」中。「複製分頁」「將分頁移到新視窗」和「讓網頁休眠」現在位於「顯示 › 分頁」。所有快速鍵照常可用，「設定 › 鍵盤快速鍵」會連同子選單列出每一個，例如「分頁 › 巢狀分頁」。 ([#585](https://github.com/ZigaoWang/zigzag/issues/585))
- 下載完成時，下載面板會從「下載項目」按鈕彈出，只顯示剛下載的檔案，其餘的在「顯示所有下載」中，幾秒後自動收起。自己打開時，最新的排在最上面：列出最近一小時的下載和仍在進行的下載，更早的在「顯示所有下載」中。 ([#586](https://github.com/ZigaoWang/zigzag/issues/586))
- 沒有打開分頁的視窗現在會顯示 Zigzag 自己的一個頁面，和瀏覽記錄、設定一樣：空間的顏色或圖片，加上 ZIGZAG 字標，淺色和深色下都是一打開就在。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#555](https://github.com/ZigaoWang/zigzag/issues/555), [#562](https://github.com/ZigaoWang/zigzag/pull/562))
- 從螢幕邊緣拉出的側邊欄裡，新分頁和 ⌘T 會在你所在的螢幕上、側邊欄旁邊打開指令列，而不是把瀏覽器視窗帶到前面。選中的結果照常在視窗裡打開，按 Esc 會關掉指令列，側邊欄仍然留著。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#560](https://github.com/ZigaoWang/zigzag/issues/560), [#598](https://github.com/ZigaoWang/zigzag/pull/598))
- 瀏覽記錄、封存和設定看起來是同一個 App 了：瀏覽記錄和封存會和設定一樣隨視窗變淺或變深，而不只是跟隨 Mac，標題列也和設定的對齊。在設定中，可收合的框（鍵盤快速鍵裡的每個選單、網站的權限）的游標停留效果不會超出圓角，選單裡快速鍵的按鍵與框邊緣的距離和名稱左側的距離一致。 ([#584](https://github.com/ZigaoWang/zigzag/issues/584))
- 開著的已固定分頁和收藏會有一層淺色底，沒有邊框也沒有圈；沒開的頁面保持平的，和 Safari、Chrome 一樣。 ([#577](https://github.com/ZigaoWang/zigzag/issues/577))
- 「輔助說明 › 報告問題」也會列出影響頁面捲動的設定：深色網頁、網址列的位置、在頁面間滑動，以及 Zigzag 限制在每秒 60 幀左右的網站數量，和上次開啟以來限制過的網站。
- 前進和返回的滑動每次看起來都一樣：顯示頁面名稱的面板固定在你開始滑動的那一側邊緣，位於頁面垂直中間，大小始終不變，過長的名稱以「…」截斷。面板出現、前一個頁面變亮的位置，正好就是放開會返回的那一點，與滑動快慢無關，頁面也始終跟著手指走。快速輕掃仍然可以返回。沒有畫面的頁面在面板顯示名稱時只顯示它的顏色。
- AI App 使用某個分頁時，頁面頂端會出現一條橫列，用一句話說明 App 正在做什麼，例如正在讀取頁面或正在「搜尋」中輸入，並附有「停止」；交給 AI App 的分頁還有「收回」。它取代了原本浮在頁面上的列：頁面移到橫列下方，頁面邊緣變成目前空間的顏色，側邊欄中該分頁的那一列會在標題後顯示一個移動的小指標。App 完成、工作階段結束或你按下「停止」時，橫列會說明，然後消失。交給 AI App 的分頁和它們空間的按鍵現在顯示指標，而不是閃光。 ([#631](https://github.com/ZigaoWang/zigzag/issues/631))
- 分頁裡的 Word、Excel、PowerPoint 和 RTF 文件可以像網頁一樣縮放：雙指捏合，或按 ⌘+ 和 ⌘−，依網頁的縮放級距變化，任何大小都清晰，分頁會記住每份文件的縮放。打開時符合視窗寬度，按 ⌘0 重新符合寬度，PDF 現在也是這樣，PDF 的右鍵選單裡有「實際大小」。捲軸變細，只在捲動時出現，除非在系統設定裡選了永遠顯示。 ([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 在分頁概覽中，你剛才所在的分頁只用卡片標出，不再同時加一圈框；空白網頁的卡片顯示圖像，不再把標題說兩次；「關閉重複的分頁」看起來是一個按鈕。圓角按鈕兩端更平滑，通知裡「復原」旁邊不再有灰色痕跡。
- 在檔案中，程式碼上方的「自動換行」改為勾選框，Markdown 表格與 CSV 表格樣式一致，工作列表的方框使用 Zigzag 自己的勾選框，並與其他項目對齊。「封存」會直接說明如何開啟封存，下載面板中「完成後打開」的標記不再像按鈕，空的下載顯示為 0 位元組。
- 下載規則和檔案類型的表單讓每個控制項從同一條邊開始，開關維持平常大小，捲動時欄位和說明也不會被捲軸擋住。設為「儲存」的檔案類型不再顯示與它無關的私密瀏覽視窗開關和代碼列表，表單也改名為「新增檔案類型」和「編輯檔案類型」。
- 「設定」›「下載」用一行安靜的文字說明列表為空，有檔案類型或規則可測試時才顯示「測試網址」。空間編輯器裡的標籤與 Zigzag 其他表單一致，「背景」的圓圈和「顏色」的圓圈一樣大，沒有可還原的內容時，「使用預設顏色」顯示為安靜的文字，而不是變淡的按鈕。
- 「開始瀏覽」等空間顏色的按鈕，指標移上去時會明顯變亮。
- 下載面板會隨著下載的增減在按鈕上方伸縮，被另一則提示取代的提示會淡入新訊息，Zigzag Mini 的工具列從頂邊滑入。「設定 › 外觀」中的「減少動態效果」現在也作用於瀏覽記錄和 Zigzag 的其他頁面。
- 在空間之間滑動時，兩個空間的顏色會在整個側邊欄中左右並排顯示，不再分成幾條色帶，「下載項目」按鈕的圓圈也一直都在。滑動返回或前進時，移動的頁面邊緣有一條細線，白色頁面疊在白色頁面上也看得清楚。
- PDF 檢視器不再加入螢光標示和附註：它只負責顯示 PDF，在預覽程式或其他 App 加的標示和附註照樣顯示；要標註的話，用下載把檔案存下來在那邊改。 ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- Mac 上的 PDF 不再有下載按鈕：和其他檔案一樣，頂部列有「在『預覽程式』中開啟」和「在 Finder 中顯示」。來自網頁的 PDF 仍保留「下載」。 ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- 沒有打開標籤頁的空間，其空白頁現在與側邊欄是同一個表面：透明玻璃下是同樣的透亮玻璃和顏色，霧面或不透明的空間則是同樣的顏色，整個視窗渾然一體，中間是 ZIGZAG 字標。設了圖片的空間仍顯示圖片，私密視窗仍是純色頁面。側邊欄和頁面之間沒有分隔線；在空間之間滑動時，整個視窗的顏色從一個空間平滑過渡到下一個，空白頁的字標在原處淡入淡出。([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在頁面上捏合以顯示所有分頁現在是一個設定：設定 › 分頁裡的「雙指捏合以顯示所有分頁」，預設關閉，觸控式軌跡板和觸控螢幕上用法一樣。以前只有觸控螢幕會這樣，而且一直開著。 ([#658](https://github.com/ZigaoWang/zigzag/issues/658))
- 分割畫面時可以把頁面上方的列收起來：在設定 › 分頁裡關掉「在分割頁面上方顯示列」，每個頁面就會延伸到頂端，指標移到頁面頂端時它的列才會蓋下來。預設和以前一樣是開著的。 ([#659](https://github.com/ZigaoWang/zigzag/issues/659))
- 延伸功能的鍵盤快速鍵可以改了：設定 › 快速鍵裡的「延伸功能」下列出每個延伸功能的命令，可以換鍵、移除，或改回延伸功能內建的；設定 › 延伸功能裡每個延伸功能的框也能直接過去。別的命令已經在用的鍵會被拒絕，並說明是哪個。Firefox 附加元件可以用 `commands.update` 改自己的快速鍵。 ([#660](https://github.com/ZigaoWang/zigzag/issues/660))
- 在側邊欄滑動切換空間時，手指越過放開即可切換的位置，Force Touch 觸控板會輕輕震一下，退回去時再震一下。([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 設定讀起來更像你自己的東西的列表。「外觀」「分頁」和「一般」把設定歸到簡單的標題下，例如「側邊欄」「背景分頁」和「你的資料」；空白列表用一行字說明如何加入；「空間」和「個人資料」像網站搜尋一樣，把每一項顯示為一個方塊，點一下即可編輯。
- 個人資料的頭像現在是個人資料顏色的人形輪廓，取代了帶有名稱首字母的方塊：在個人資料選單和「設定 › 個人資料」中。
- 在分頁概覽中，卡片上的 × 現在是一個小圓形按鈕，× 更清楚，在淺色和深色網頁上都容易看到，指標移到上面時會亮起。
- 小播放器的控制按鈕更安靜了，像 Mac 內建的子母畫面一樣，在任何影片上都看得清：帶柔和陰影的白色圖像，大小和粗細一致；時間軸在指標移上去時會稍微變粗；網站名稱只在放得下時才顯示。停靠到側邊欄時，卡片上只留影片本身的控制按鈕，和側邊欄的按鈕一樣大。正在播放那一列的標題會像分頁的一樣，在按鈕前漸隱，完整標題可在提示中看到。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 結束前詢問的視窗現在是一張小卡片：上方是 Zigzag 的圖像，下方置中顯示問題和接下來會發生什麼，「取消」和「結束」並排。
- 切換分頁不再等待頁面繪製：分頁會立刻以你離開時的樣子出現，真實頁面一準備好就接手顯示，在大型頁面之間切換也很流暢。
- 停靠在側邊欄的小播放器會隨影片的形狀變化，從 16:9 到正方形，直式影片不再放在一個寬寬的黑框裡。下面那一列「正在播放」成了它的標題列，只顯示網站、標題和音量；暫停、「從側邊欄取消停靠」和關閉只在小播放器上。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 離開一個正在有聲播放影片的分頁，小播放器會馬上出現，每次都是，而且一出現裡面就有影片的畫面，位置始終是「設定 › 分頁 › 小播放器」裡選的：懸浮，或是在側邊欄中。只有這個設定，以及小播放器或正在播放那一列上的停靠按鈕，才會改變它出現的位置：把小播放器拖到側邊欄上不再停靠，停靠的影片也不能再拖出去。側邊欄隱藏或太矮放不下影片時，它會浮在外面，不再藏進那一列；最小化或關掉過的小播放器，下次在影片播放時離開那個分頁，還會再出現。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 網站設定中的使用者代理會寫明預設傳送的是什麼，如「預設（Safari 27.3）」；Safari 和 Safari（最新）傳送的內容與之相同時不再列出。設定中也是同一個選單。感謝 [Lakeland97](https://github.com/Lakeland97)。([#724](https://github.com/ZigaoWang/zigzag/pull/724))
- 結束前的確認框改為 macOS 提醒的大小：圖示更小，文字為一般字級，圖示、文字和按鈕四周的留白一致。
- 擷取後，圖片本身會依原本的比例、以更大的尺寸出現在頁面角落，並短暫顯示「已複製」。指標移到上面會出現「複製」和「儲存」，上方兩角是「關閉」和「分享」；仍可像以前一樣拖到其他 App。拖出時它是真實的檔案，終端機、聊天 App 和上傳欄位也都能接收。拖出後它不再自動收起。
- 網站的提示、詢問和登入面板，標題上方與按鈕下方的留白一致，內文也與標題對齊。
- AI 應用程式要求使用你在某網站的登入狀態時，卡片上關於會複製什麼的說明改為正常閱讀字級。
- 在空間規則面板中，「符合」選單與其他控制項從同一邊緣開始，說明按鈕緊接在後。
- 暫時不能按的主要按鈕（例如填好欄位前的「新增」）不再是褪色的彩色，而是淺色和深色模式下一樣的普通灰色按鈕。
- 在「在手機上開啟」中，QR 碼放在一塊帶留白的圓角白色底板上，深色模式下不再像一塊生硬的白色方塊。
- 網頁上方的腳本通知會把佔兩行的標題在圖示旁置中對齊。
- 在有開關的面板裡（例如「固定網頁」和檔案類型的面板），開關的標籤不再把其他欄位和選單從它們的標籤旁推開。
- 「報告問題」把傳送報告的四種方式改為可點按的列，每列下方用一句話說明作用；上方關於報告內容的說明也更短了。
- 「自訂使用者代理」面板會把整個使用者代理分幾行完整顯示，標題旁也像其他面板一樣有圖示；按 Return 仍會使用它。
- 頁面尺寸面板把寬度和高度並排放置，每個欄位只佔尺寸所需的寬度。
- 在匯入視窗中，每個瀏覽器的圖示和名稱都與上方標題對齊，只有所選列的顏色會延伸到外側。
- 在「設定 › 下載」中，規則和檔案類型的開關與變更按鈕會延伸到列表邊緣，「刪除」在指標停留時出現在它們前面；「規則從上往下執行」只在有兩條或更多規則時顯示。
- 短暫顯示「已複製」或「已清除」的按鈕在此期間保持原樣，不再變灰；這時點按仍然不會有任何動作。
- 「設定 › 延伸功能」在未安裝延伸功能時顯示置中的提示：「尚無延伸功能」、去哪裡找、「取得延伸功能」，下方是「從檔案安裝…」。
- 「設定」中空列表的那一句（例如「網站權限」下的）改用列說明那種較小的次要文字。
- 「安裝為 App」會立即顯示網站的圖示或首字母，網站自己的大圖示載入後再換上，不再是空白處的載入指示。
- 腳本通知的關閉按鈕在單行通知中置中，通知較長時與標題第一行對齊。
- 提示會隨所選內容改變的欄位（例如規則的格式或書籤的名稱）也會用和其他欄位一樣的淺色顯示提示。
- 所有帶文字的按鈕不論大小都是同一種兩端全圓的形狀：結束確認框、新手導覽、更新卡片上的「重新啟動」等原本是圓角矩形的按鈕也一樣。

### 修正
- 網址列設為自動隱藏時，網址列自己歸位、被視窗頂端的指標或 ⌘L 叫回來時，頁面不會再在不動的指標下跳一下：頁面會捲動同樣的距離，你指著的東西留在原處。在頁面最頂端頁面仍會移動時，網站的懸停效果、指標形狀和左下角的連結位址也會立刻跟上，不用等下次移動指標。感謝 [Kronight](https://github.com/Kronight)。([#645](https://github.com/ZigaoWang/zigzag/issues/645))
- Zigzag 給延伸功能 API 加入的常數（例如 `chrome.scripting.ExecutionWorld`）在延伸功能執行期間會一直保留。以前 Bitwarden 的背景在某些啟動時找不到它們，還沒來得及把指令碼加到網頁裡就停下了。 ([#638](https://github.com/ZigaoWang/zigzag/issues/638))
- 設定裡「下載內容儲存到」的選單像 Safari 一樣，只在資料夾前顯示 Finder 圖像：「下載項目」和你選過的資料夾以 Finder 裡的名稱顯示，接著是沒有圖像的「每次詢問」，分隔線下面是「選取資料夾…」。以前「每次詢問」和「選取資料夾…」前面是地球圖像。
- 選了語言後出現的提示裡，按「取消」會保留 Zigzag 現在的語言，選單也會變回去；按「稍後」會在下次開啟 Zigzag 時切換。以前按了「取消」，下次啟動還是會切換。
- 在 GitHub 這類瀏覽時會自己改網址的網站上，輕掃返回上一頁時又會顯示那一頁的畫面，而不只是它的名稱。還沒有畫面的頁面滑入時，圖示和名稱會一直留在看得到的地方；GitHub 這樣的深色圖示在深色的名稱面板上也看得清了。 ([#625](https://github.com/ZigaoWang/zigzag/issues/625))
- 用 SingleFile 這類延伸功能儲存的網頁能下載完成了。以前儲存可能停在 0 KB，延伸功能一直在等。([#623](https://github.com/ZigaoWang/zigzag/issues/623))
- 點按的連結要用 Mac 上沒有的 App 打開時，例如沒裝騰訊會議時的 wemeet: 連結，現在會像 Safari 一樣在頁面上方說明，標籤頁、Zigzag Mini 和已安裝的 App 裡都是。以前點按沒有任何反應。頁面自己跳轉到這類連結時，仍然不會顯示任何內容。([#609](https://github.com/ZigaoWang/zigzag/issues/609))
- 英文網頁不會再因為選單和按鈕被提示從其他語言翻譯，例如 CloudKit 主控台之前被認成荷蘭文。和 Safari、Chrome 一樣，Zigzag 以網頁宣告的語言為準，只有句子夠多時才根據內文判斷。
- 開啟「從螢幕邊緣拉出側邊欄」後，前面是 Zigzag Mini 或已安裝的 App 時，推到螢幕邊緣也會拉出側邊欄，和在其他 App 上方一樣。以前這時沒有反應。感謝 [Lakeland97](https://github.com/Lakeland97)。([#613](https://github.com/ZigaoWang/zigzag/issues/613))
- 在 Mac 上的 Markdown 檔案中，點按指向 Mac 上另一個檔案的連結會打開它，用「上一頁」和「下一頁」在兩者之間切換也都能再次顯示。以前點按沒有任何反應。([#594](https://github.com/ZigaoWang/zigzag/issues/594))
- Dark Reader 的「使用系統顏色方案」會跟隨 Mac 了。延伸功能的彈出式視窗之前跟隨視窗所在空間的淺色或深色，而不是跟隨 Mac，導致 Dark Reader 把深色的 Mac 當成淺色；現在它和延伸功能在標籤頁中的頁面一樣跟隨 Mac。Dark Reader 傳給網頁框架的訊息也能送達了。([#593](https://github.com/ZigaoWang/zigzag/issues/593))
- 網站再也無法透過網頁 window 上的名稱認出 Zigzag：Zigzag 用於通知、全螢幕、迷你播放器的「上一個」和「下一個」、密鑰和本機回送呼叫的指令碼，以前會在那裡留下 `__zigzagNotification` 之類的名稱和符號，現在一個也不留。([#591](https://github.com/ZigaoWang/zigzag/issues/591))
- 網頁左下角的連結網址不再擋住對它下方連結的點按：點按會落到網頁上，指標停在網址上時它會變淡。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#592](https://github.com/ZigaoWang/zigzag/issues/592), [#599](https://github.com/ZigaoWang/zigzag/pull/599))
- 載入線只在網頁真的有進展時才會前進。不再回應的網站會讓它停在原處，不會慢慢爬向終點；沒有新內容送達時，載入線會輕輕地明暗起伏。感謝 [Lakeland97](https://github.com/Lakeland97)。 ([#548](https://github.com/ZigaoWang/zigzag/issues/548), [#575](https://github.com/ZigaoWang/zigzag/pull/575))
- 關閉分頁或分頁進入休眠時，如果 macOS 的「螢幕使用時間」在釋放網頁時出了問題，Zigzag 不會再偶爾結束。
- 所在磁碟未連接的已安裝 App 會留在「設定 › 一般 › 已安裝的 App」中，標為「所在磁碟未連接」，磁碟一接回就能再用。以前它會連同工具列設定一起從列表中消失，直到你打開這個 App。感謝 [Lakeland97](https://github.com/Lakeland97)。([#574](https://github.com/ZigaoWang/zigzag/issues/574))
- 無法儲存的下載會說明是哪個資料夾、為什麼，而不只是「未完成」：「下載」所在磁碟未連接、已經不在了、不是資料夾，或是唯讀的。感謝 [Lakeland97](https://github.com/Lakeland97)。([#588](https://github.com/ZigaoWang/zigzag/issues/588), [#597](https://github.com/ZigaoWang/zigzag/pull/597))
- 左右滑動前往和返回看起來更安靜，也不會再卡住了。箭頭換成一個圓形氣泡，停在頁面邊緣內側，不會再在側邊欄或頁面邊緣被切掉，滑動時從中間慢慢填滿。剛開始滑時頁面緊跟手指。氣泡填滿時放開手指、Mac 卻漏掉了這個動作，下次碰觸控式軌跡板時照樣會前往或返回，不會一直停在螢幕上；返回之後馬上捲動，也不會再閃一下舊頁面。 ([#579](https://github.com/ZigaoWang/zigzag/issues/579))
- 在觸控螢幕上，滑動會鎖定起手的方向，和 iPad 一樣：左右滑不會再讓頁面上下捲動，就算一根手指已經在動、另一根才落下，兩指照樣能前往或返回。起手是上下滑的，照常捲動。 ([#581](https://github.com/ZigaoWang/zigzag/issues/581))
- 下載中途卡住時，下載面板和「下載項目」按鈕的進度環會顯示它實際到達的進度，而不是停下前四分之一秒的數值。感謝 [Lakeland97](https://github.com/Lakeland97)。([#571](https://github.com/ZigaoWang/zigzag/issues/571), [#580](https://github.com/ZigaoWang/zigzag/pull/580))
- 在另一台 Mac 移除某個資料夾或空間的同時，放進該資料夾或固定到該空間的分頁不會再在兩台 Mac 上都消失，而是留在空間頂部或第一個空間裡。
- 按一下從螢幕邊緣叫出的側邊欄旁的網頁後，選單列裡的分頁和空間指令（例如「下一個分頁」）會作用於它所在視窗的分頁，和這些指令的快速鍵一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#558](https://github.com/ZigaoWang/zigzag/issues/558), [#573](https://github.com/ZigaoWang/zigzag/pull/573))
- 在 120 Hz 顯示器上被壓到 60 fps 左右的網頁，現在會在壓低後再測一次；像較重的 bilibili 首頁這樣壓低後捲動反而比滿速更慢的網頁，會在你停止捲動後回到滿速，之後也不會再被壓低。感謝 [Kronight](https://github.com/Kronight) 的回報。([#602](https://github.com/ZigaoWang/zigzag/issues/602))
- 下載面板開啟時，檔案被移動或刪除也會被發現，無需重新開啟：該列會顯示「已移動或刪除」，按鈕則可以重新下載。感謝 [Lakeland97](https://github.com/Lakeland97)。([#616](https://github.com/ZigaoWang/zigzag/pull/616))
- AI 應用程式列出你的標籤頁時，不再包括你在 Zigzag 中打開的檔案，以及「設定」「瀏覽記錄」等 Zigzag 自己的頁面：檔案的位址會透露 Mac 的使用者名稱和檔案夾名稱。AI 應用程式只能看到網站。 ([#633](https://github.com/ZigaoWang/zigzag/issues/633))
- 「入門」的卡片會移到 Zigzag Mini 和空間編輯器旁邊，不再被它們擋住；「跳過」每次都直接進入下一步，不會連你還沒看到的那一步也跳過；指標移到「開始瀏覽」上時，它仍是空間的顏色。
- macOS 結束繪製空白空間的頁面後（記憶體不足時可能發生），空白空間會重新顯示 ZIGZAG 字標。
- 前後滑動：在大型顯示器上，標籤頁也會保留最近六個頁面的圖片；網頁 App 不再在每次點按和捲動時為整個頁面拍圖；快速查看文件和檔案頁面按顯示的樣子拍下，包括檔案的列；載入超過 10 秒的頁面會一直保留圖片直到頁面出現；開啟「減少動態效果」時，點按不再落到離開的頁面上；滑動標記上的名稱置中顯示。
- 在 reddit 這類不完整載入就切換頁面的網站上前進和後退時，會顯示你要前往的頁面：滑動的畫面會一直顯示到網站畫好這個頁面，最多一秒；在自己處理連結和瀏覽記錄的網站上，網址列也會跟著變。 ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- Firefox 版 uBlock Origin 現在能完整啟動。Zigzag 支援了 Firefox 讓附加元件向網站加入指令碼的方式，uBlock 用它來為每個網站套用過濾規則；對於 Zigzag 無法比對其連結的選單項目，也會保留而不是拒絕。先前，它的背景會在啟動途中停下，彈出視窗和控制面板一直是空的。感謝 [farfromrefug](https://github.com/farfromrefug)。([#629](https://github.com/ZigaoWang/zigzag/issues/629))
- 從這台 Mac 上的 App 加入的密碼管理器 Safari 延伸功能現在也算作密碼管理器：Dashlane、1Password、Bitwarden 等開啟時，Zigzag 會像對它們的 Chrome 延伸功能一樣，不再填入，也不再提示儲存。感謝 [Lakeland97](https://github.com/Lakeland97) 發現這個問題。([#632](https://github.com/ZigaoWang/zigzag/issues/632))
- 擴充功能設定的代理伺服器，現在在你關閉或移除該擴充功能時立即失效，即使它這次還沒啟動。先前，頁面會一直經過這個代理伺服器，直到重新啟動 Zigzag。([#647](https://github.com/ZigaoWang/zigzag/issues/647))
- Zigzag 等待 WebKit 或 macOS 其他部分回應時的卡頓，現在會記進「輔助說明 › 報告問題」；一直不結束的卡頓也會在 3 秒後記下，所以強制結束的那次也在裡面。以前它們被當成 Zigzag 在等事情做，沒有記下。([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 開著好幾個延伸功能時，打開、切換和載入標籤頁不會再讓 Zigzag 每查一次延伸功能設定就去存取磁碟上的延伸功能資料夾，之前這可能讓視窗卡住。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 在分頁裡打開 PowerPoint 檔案不再讓 Zigzag 卡住：Quick Look 會在獨立的程序裡繪製投影片，無法顯示的文件也會在幾秒內說明，不再留下空白分頁。([#652](https://github.com/ZigaoWang/zigzag/issues/652))
- Zigzag 在使用時於主執行緒上做的磁碟工作更少了：側邊欄不再到磁碟上重新查找已經找過的固定頁面圖像，空間和固定標籤頁在背景儲存，關閉的標籤頁的圖片在背景刪除，下載面板每次更新時只檢查一次每個檔案，而不是好幾次。下載列表和從檢視器儲存的 PDF 也在背景寫入。([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 網站設定裡的「安全連線」在所有 https 頁面上都能打開憑證，包括由 Service Worker 提供的網站，例如 linux.do 這類 Discourse 論壇：WebKit 沒有憑證時，Zigzag 會向網站取得，拿不到時會直接說明。 ([#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 指標停在網站設定等 Zigzag 面板上時，下面的收藏標題、頁面連結之類的提示和懸停效果不會再透出來了。 ([#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 在傳送檔案較慢的網站上點擊下載，下載面板會立刻顯示它並寫著「正在開始…」；它開始期間再點一次，會顯示這個下載，而不是把檔案下載兩次。選了「每次詢問」時，儲存表單會在你點擊的視窗上、在最前面打開。([#648](https://github.com/ZigaoWang/zigzag/issues/648))
- 頁面忙碌時自己進入睡眠的標籤頁（例如 Mac 記憶體不足時），現在也會保留頁面的 sessionStorage，所以把登入資訊放在那裡的 Microsoft 365 等網站，回來時不會再要你重新登入。感謝 [retorquere](https://github.com/retorquere) 一直幫忙追蹤。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 打開有很多標籤頁的 Zigzag 時，標籤頁的上一頁下一頁記錄、圖片和圖像都在背景讀取；新標籤頁不再到磁碟上找它不可能有的圖片；指令列裡什麼都沒輸入時的瀏覽記錄也在背景讀取。工作階段 Cookie 和 sessionStorage 也在背景儲存，結束時仍會等最後一次儲存完成。([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 下載的檔名更穩了：只差大小寫的兩個名稱，在不分大小寫的磁碟上會各有各的名稱；對磁碟來說太長的名稱會縮短，副檔名保留；以點開頭的名稱儲存時去掉點，網站沒辦法留下隱藏檔案；延伸功能要覆寫的東西取代不了時，存在它旁邊，而不是存到下載項目。感謝 [Lakeland97](https://github.com/Lakeland97)。([#635](https://github.com/ZigaoWang/zigzag/issues/635))
- 淺色視窗裡開著深色頁面時，PDF 上方的標題不再是深底深字，而是在頁面周圍的深色上顯示淺色；PDF 工具列的按鈕間距也統一了，選中的按鈕是圓的，不會貼著旁邊的按鈕。 ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- 「此網站的更多設定」裡的相容模式在關閉時會說明什麼時候用；憑證頁面在「正在檢查…」時和拿不到憑證時也顯示圖示，文字位置不再跳動。 ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 網站控制裡的延伸功能格線左右都和文字對齊；拿不到憑證時有「再試一次」；下載要等檔案開始傳來才顯示暫停；設定 › 開發者裡的受信任的憑證為空時會顯示「暫無」。 ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 設定 › 開發者裡，功能旗標的標題和上面各部分一樣是小標題；受信任的憑證旁邊的按鈕改為「新增伺服器…」。 ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 選了「每次詢問」時，取消儲存表單不會再彈出空的下載面板：選好儲存位置之前什麼都不顯示，取消的下載不留任何痕跡。 ([#661](https://github.com/ZigaoWang/zigzag/issues/661))
- 已安裝 App 的視窗裡，「網站設定」按鈕現在順著視窗的圓角，面板在它下方對齊；懸停連結時顯示的位址也均勻地落在頁面的圓角裡。 ([#662](https://github.com/ZigaoWang/zigzag/issues/662))
- 在 MacBook Air 這類較慢的 Mac 上，在空間之間滑動更穩了：視窗靜止時就會準備好左右兩邊的空間，滑動的第一下只需移動；滑向空白空間或從空白空間滑走時，鬆開手指後會立即繼續，不用等切換完成。([#650](https://github.com/ZigaoWang/zigzag/issues/650))
- 在空間之間連續滑動時，每滑一次就移動一個空間，和 iPhone 上一樣：上一次滑動還在落位時開始的新滑動，會從視窗目前的位置接著走，朝手指滑動的方向前進，不再彈回去。([#663](https://github.com/ZigaoWang/zigzag/issues/663))
- 在側邊欄的空白處點一下，現在會取消選取的分頁（例如 ⌘A 選取的），不會開啟分頁或捲動；按 Esc、點一個分頁或切換空間也會取消。([#667](https://github.com/ZigaoWang/zigzag/issues/667))
- 匯入書籤時，每個檔案夾裡的順序會和原瀏覽器或檔案一致，檔案夾也在原本的位置；沒有名稱的書籤維持沒有名稱：書籤列只顯示圖像，選單、書籤頁面和命令列裡以淺色顯示網址。感謝 [farfromrefug](https://github.com/farfromrefug)。([#630](https://github.com/ZigaoWang/zigzag/issues/630))
- 在 macOS 26 及以上，休眠的分頁或重新啟動後恢復的分頁會保留其中每個網站和框架的 sessionStorage，例如它經過的 Microsoft 登入頁，而不只是頁面自己的，即使頁面忙得來不及回應也一樣，所以 Microsoft 365 這類登入不會再掉。感謝 [retorquere](https://github.com/retorquere) 一直堅持回報。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 網頁上沒有符合的結果時，尋找列的上下箭頭會變暗；瀏覽記錄為空時，「清除瀏覽記錄」按鈕無法按下。([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- 對話框左側的低調按鈕（例如「新功能」裡的「所有版本說明」）現在與右側主按鈕離面板邊緣一樣遠。「設定」›「延伸功能」在載入時不再顯示空白的「已安裝」列表；「報告問題」以簡單的句子說明報告包含哪些內容。([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- 正在播放聲音的分頁，喇叭圖示現在固定在側邊欄 × 的左邊，畫法和 × 一樣，指向或選取分頁時也不會移動；長標題會在喇叭前面漸隱，不再提早斷掉。感謝 [OnurrUgur](https://github.com/OnurrUgur)。([#669](https://github.com/ZigaoWang/zigzag/issues/669))
- 下載開始時，下載面板又會從下載按鈕裡彈出來了，選了「每次詢問」按儲存之後也一樣，顯示進度，可以直接打開、在 Finder 中顯示或取消。([#674](https://github.com/ZigaoWang/zigzag/issues/674))
- 在空間之間滑到底、手指還沒放開時，收藏的樣子和放開後一樣：過了一半就換成下一個空間的淺色或深色，並顯示你在那個空間正在看的收藏。([#682](https://github.com/ZigaoWang/zigzag/issues/682))
- 開啟 設定 › 分頁 › 離開 Zigzag 時顯示小播放器 後，點到別的 App 時，只要視窗還看得到（在那個 App 旁邊或另一個顯示器上），影片就不會再跑進小播放器。視窗被完全擋住、縮到 Dock、隱藏或切到別的桌面後才會移過去。感謝 [Lakeland97](https://github.com/Lakeland97)。([#496](https://github.com/ZigaoWang/zigzag/issues/496), [#683](https://github.com/ZigaoWang/zigzag/issues/683))
- 把分頁拖出側邊欄再拖回原位放開，它會留在原處，不會跑到上面那個分頁下面。拖動時要把分頁放到另一個下面，現在得明確往右移一整格，放開前那條線會縮排顯示。([#686](https://github.com/ZigaoWang/zigzag/issues/686))
- 規則轉交的連結現在會在送出時像下載一樣飛向下載按鈕。下載面板裡轉交過的檔案那一列現在可以打開檔案、在 Finder 中顯示，macOS 清掉檔案後會顯示「已移動或刪除」。感謝 [Lakeland97](https://github.com/Lakeland97)。([#698](https://github.com/ZigaoWang/zigzag/issues/698), [#699](https://github.com/ZigaoWang/zigzag/issues/699))
- 設為「在特定網站上」的延伸功能現在會顯示它請求了但存取不到的網站：「設定 › 延伸功能」在「此延伸功能請求的網站」下列出它們，每個都有「允許」按鈕，延伸功能的選單裡也會顯示「請求存取」。「允許」只給它在這個網站上請求的權限，不會多給。以前它在這些網站上的請求會直接失敗，也看不出原因。感謝 [Lakeland97](https://github.com/Lakeland97)。([#688](https://github.com/ZigaoWang/zigzag/issues/688))
- 開啟「設定 › 分頁 › Vim 按鍵」，並在「設定 › 鍵盤快速鍵」裡把 ⌃J 和 ⌃K 也設給「下一個分頁」和「上一個分頁」時，指令列開啟期間這兩個鍵會在它的清單裡移動。以前它們會在指令列後面切換分頁。感謝 [Laughing0900](https://github.com/Laughing0900)。([#567](https://github.com/ZigaoWang/zigzag/issues/567))
- 新加入的擴充功能現在在和 Chrome 一樣的位址上執行，像 Meta 的 Muse 側邊欄這類只信任 Chrome 擴充功能的網站也能在裡面載入。已經安裝的擴充功能保留原本的位址和資料。([#668](https://github.com/ZigaoWang/zigzag/issues/668))
- 移除擴充功能時現在會和 Chrome 一樣把它儲存的資料一起移除，再加回來就是全新的狀態。 ([#668](https://github.com/ZigaoWang/zigzag/issues/668))
- 刪除一份擴充功能還在使用的個人資料後，點按、打字或下載有變化時 Zigzag 不會再結束。([#694](https://github.com/ZigaoWang/zigzag/issues/694))
- 開啟 設定 › 分頁 › 離開 Zigzag 時顯示小播放器 後，回到 Zigzag 時影片所在的視窗看得到但沒點過（例如擋著它的 App 結束了，或另一個 Zigzag 視窗移開了），影片和頁面也會回到分頁。以前影片會留在小播放器裡，視窗一直是黑的，直到點一下視窗。感謝 [Lakeland97](https://github.com/Lakeland97)。([#690](https://github.com/ZigaoWang/zigzag/issues/690))
- Zigzag 用一整天也更省記憶體：關掉的標籤頁會把頁面徹底放掉，不再像以前那樣每個留下一 MB 多；Zigzag 存的標籤頁和頁面截圖也有上限，Mac 記憶體不足或 Zigzag 在背景待了一陣子時會放掉。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 切換空間、關閉分頁，以及在側邊欄中捲動很長的分頁列表時都保持流暢：側邊欄會重複使用既有的列，而不是每次都新建。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 網址列不是自動隱藏時，捲動網頁讓 Mac 少做不少事：列不會藏起來，Zigzag 就不再跟著網頁的每一下捲動。 ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 在一個淺色、一個深色的兩個透明空間之間滑動時，視窗的玻璃不再在半途突然從深灰變成淺灰：它會像上面的顏色一樣，隨著手指從一種過渡到另一種；切換空間時也一樣。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在淺色空間和深色空間之間滑動後放手時，側邊欄的按鈕和網址不再以原本的樣子閃一下：它們會保持手指下的樣子，直到視窗也變成這樣，再從原本的狀態淡入。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 網頁無法透過代理開啟時，錯誤頁面會說明是哪個代理：這台 Mac 上的代理 App（如 Clash 或 Surge）及其位址，或設定它的延伸功能名稱。代理中斷連線不會再被說成離線或網址有誤，Mac 例外清單裡的網站也不會算到代理頭上，頁面會建議檢查代理 App 是否在執行，而不是關掉代理。延伸功能設定的代理需要密碼時，現在會像 Chrome 一樣詢問你；延伸功能設定了 Zigzag 暫時無法使用的代理類型（如 SwitchyOmega 的自動切換）時，頁面會寫出是哪個延伸功能。「輔助說明 › 報告問題」會寫明開著哪些代理。 ([#697](https://github.com/ZigaoWang/zigzag/issues/697))
- 依賴工作階段 Cookie 的登入（如 Microsoft 365 和 Azure DevOps）現在即使在 Zigzag 累積了許多網站的工作階段 Cookie 後，重新啟動也能保持：超出為下次啟動保留的上限時，留下的是網站最近設定的那些，而不再是依名稱排在前面的，以前這可能把 Microsoft 的登入擠掉。「輔助說明 › 報告問題」現在也會寫明結束時保留了什麼、啟動時放回了什麼。感謝 [retorquere](https://github.com/retorquere)。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 在空間之間滑動時，網址會像分頁一樣跟著自己的空間一起滑動：即將到來的空間帶著自己的網址，以自己的淺色或深色出現，所以網址不會閃爍、變空白或在半路切換。按鈕、圓點和喜好項目留在原處，隨著手指變為新空間的淺色或深色，並在分頁到位時同時完成，不會延遲。滑到之前開過頁面的空間時，滑動不會再卡一下。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在裝有 Safari 26 之前版本的 Mac 上登入 Slack，不再顯示瀏覽器不受支援。Slack 會拒絕這些版本，所以現在 Slack 的頁面會被告知 Zigzag 是 Safari 26。感謝 [Br04lkv4m](https://github.com/Br04lkv4m)。([#708](https://github.com/ZigaoWang/zigzag/issues/708))
- 在頁面上按 ⌘← 和 ⌘→ 又只後退或前進一頁了，之前在 GitHub 等網站上會一次走兩頁。自己使用這兩個鍵的頁面現在會收到它們，和 Safari 一樣。感謝 [henrikbroselid](https://github.com/henrikbroselid)。([#709](https://github.com/ZigaoWang/zigzag/issues/709))
- 開啟 設定 › 分頁 › 離開 Zigzag 時顯示小播放器 後，完全捲出頁面的影片，在你切換到其他 App 時會進入小播放器，即使視窗還看得見。還有一半看得見的話，它就留在頁面裡。感謝 [Lakeland97](https://github.com/Lakeland97)。([#691](https://github.com/ZigaoWang/zigzag/issues/691))
- 在歡迎視窗裡，「把你的東西搬過來」在 Mac 上找不到其他瀏覽器時會顯示「選取檔案…」，用於匯入密碼、書籤或 Safari 輸出的檔案；Mac 在淺色和深色之間切換時，核取方塊的顏色也保持正確。([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- 在空間之間滑動後放手時不再閃爍。視窗的顏色會從手指離開時的樣子接著過渡到新空間的顏色，而不是先停一下再跳過去。在一個淺色、一個深色的兩個透明空間之間，玻璃不再在到位後過一會兒或下一次滑動開始時跳變。把滑動一直滑到底、停住再抬起手指時，網址列、按鈕和空間圓點不再以原本空間的淺色或深色閃一下。滑到已休眠的分頁時，它的畫面會一直保留到頁面恢復，而不是先變成空白。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在深色透明空間裡，把視窗或側邊欄拉大後，新出來的部分不再缺少霧面效果。另外，滑動到頁面還在載入的空間後馬上選擇另一個分頁，第一個頁面的畫面不再短暫留在上面。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 開啟 iCloud 同步後，Zigzag 在你瀏覽時把同步狀態寫入磁碟的次數大幅減少。macOS 曾因寫入過多標記過一個 Beta 版。
- 沒有開啟的視窗時，從已安裝的網頁 App、Zigzag Mini、AppleScript 或 AI App 在新視窗中打開連結，不會再取代 Zigzag 為下次保留的分頁。沒有開啟的視窗時，它們現在會像 ⌘N 一樣，先恢復你儲存的視窗。Mac 突然斷電導致儲存的工作階段沒寫完時，會打開 Zigzag 保留的上一份副本，而不是一個空視窗。
- 把開啟的固定分頁拖到下面的分頁裡，放在分割畫面旁邊或分割畫面上，側邊欄裡不會再在分頁上方的那條線上留下它那一列的副本。
- 視窗大小改變後再開始滑動，空白空間的 ZIGZAG 字標不再閃一下跳到旁邊。另外，滑動時用點按或快速鍵切換空間，頁面上不再留下某個空間的畫面。
- 滑動回到並排顯示兩個頁面的空間時，落定的一刻不再停頓一下。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 在空間之間滑動後放開時，分割畫面中的頁面以及側邊欄按鈕、空間圓點和收藏的顏色會繼續流暢移動，不再停頓一下。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 滑動進入或離開分頁處於分割畫面的空間時，頁面全程並排顯示，不再是其中一個被拉伸鋪滿視窗。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 分割顯示裡有固定分頁、收藏或書籤時，⌘Z 也跟一般分頁一樣好用了：把這個網頁關掉或卸載，⌘Z 能讓它回到另一個網頁旁邊；「以分割顯示開啟」也能復原，網頁不會還開著。
- 在 Slack 上，Zigzag 告訴它是 Safari 26，網站設定的使用者代理卻顯示「預設」。現在這一行會顯示 Safari 26 和原因，設定 › 隱私 › 網站權限裡也會列出，選單裡的「Zigzag 自己的」可以改為傳送 Zigzag 自己的使用者代理。感謝 [Lakeland97](https://github.com/Lakeland97)。([#715](https://github.com/ZigaoWang/zigzag/issues/715))
- 像 YouTube Shorts 這樣的影片串流，影片進入小播放器（浮動或停靠在側邊欄）後會停在你離開時的那一部：不會再為了顯示比視窗還大的影片、或一部一部吸附的影片串流裡的影片而捲動網頁，停靠時網頁大小也不再跟著變一點點。從沒有網頁上方列的分頁切回來時，網頁也不會再先按另一個高度排一遍。([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 把連結轉交給 aria2 這類服務的下載規則，不再傳送 Zigzag 只是從網址裡猜出來的檔案名稱；以前網址裡沒有名稱的檔案會被存成 UUID 或一串雜湊。像 aria2 的 out 這樣只有 {filename} 的參數，在名稱是猜的時候會被省略，服務就會用網站提供的名稱。網站隨檔案傳來的名稱會照常傳過去；只有一個權杖而且沒有值的參數（例如 {referrer}）也同樣會被省略；轉交還在進行時再點一次的下載只會轉交一次。感謝 [Lakeland97](https://github.com/Lakeland97)。([#714](https://github.com/ZigaoWang/zigzag/issues/714))
- 聽得到聲音的播放中影片，不管是怎麼開始的、有多短，第一次離開它的分頁時就會跟到小播放器裡；從連結或縮圖打開的影片不用再等到第二次。沒有聲音的短片、你靜音的分頁裡的影片，以及離開後馬上回來的分頁，都不會出現小播放器。「正在播放」列上的「顯示影片」會用圖示表明影片去哪裡（側邊欄還是浮動），按兩下也不會把你帶離目前的分頁，從螢幕邊緣出來的側邊欄裡的那一列也有它。 ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 在空間之間滑動進入或離開分割畫面時，每個頁面上方的列全程都在；如果你關掉了列，就一直不顯示。不再是放開後列才出現、頁面往下跳一下。頁面之間的縫隙也一直都在，不再在放開時合上一瞬。 ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 切換到無法以你離開時的樣子顯示的分頁（離開超過一天、之後改變過大小、已經到了別的網址，或是在背景打開的）時，也不再等待頁面繪製：頁面自己的顏色會先顯示片刻，頁面一準備好就接手顯示。寬度超過 1280 點的頁面現在也會以你離開時的樣子出現。
- 在分頁概覽中，分割畫面的卡片會像視窗裡那樣顯示每個網頁：網頁上方有它的列（上一頁、下一頁、重新載入和位址），網頁之間的間距和圓角也一樣。以前這些列不見了。關閉「設定 › 分頁 › 在分割頁面上方顯示列」時，卡片上也沒有列。檔案的卡片也會在檔案上方顯示它的列。
- 延伸功能在收聽分頁時，如果 macOS 的音訊服務不再回應，延伸功能的擷取現在會在幾秒後結束並釋放 WebKit 的聲音，而不是一直開著。感謝 [Lakeland97](https://github.com/Lakeland97)。([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 離開正在播放影片的分頁時（例如打開設定或滑到另一個空間），Zigzag 不會再偶爾結束。
- 朗讀文字的擴充功能不會再在 macOS 語音服務沒有回應時讓 Zigzag 卡住：幾秒後擴充功能會收到朗讀失敗的通知，下一次朗讀會改用新的語音。 ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 像 SingleFile 這樣把網頁存成檔案的擴充功能，即使 Mac 很忙，也總能知道下載已經完成。
- 開啟「每次詢問」時，從其他 App 開啟的下載連結會重新詢問檔案要存到哪裡，Zigzag Mini 不再連同儲存表單一起關閉。儲存表單還開著時關閉視窗，下載會被取消，不再一直等待。感謝 [sarekhamri](https://github.com/sarekhamri)。([#726](https://github.com/ZigaoWang/zigzag/issues/726))
- 只在使用麥克風或相機的頁面（例如正在錄音的語音轉文字網站），在沒有播放任何內容時，側邊欄底部不再出現帶暫停和音量的「正在播放」卡片。
- 關閉「無邊框網頁」時，網頁上方列中的視窗按鈕與網頁左邊緣的距離和與上邊緣的一樣，不再緊貼邊緣。([#727](https://github.com/ZigaoWang/zigzag/issues/727))
- 開啟「較短的浮動側邊欄」且網頁上方沒有網址列時，滑出浮在網頁上的側邊欄會顯示視窗按鈕，隨時都能用滑鼠關閉視窗。([#728](https://github.com/ZigaoWang/zigzag/issues/728))
- 「入門」卡片在每種語言下都會顯示目前是第幾步和全部文字，視窗很窄時也一樣：一行放不下時，步數、標題和說明會佔滿卡片寬度、依需要分成多行，按鍵、「略過」和 × 放在下面。
- 滑動到另一個空間時，網址列的延伸功能按鈕和閱讀器在抵達時就已顯示，不再晚一下才冒出來；滑動停下時側邊欄也不再微微挪動。
- 更新後的提示不再蓋在入門指南上：它會等到指南完成或結束，然後出現一次。
- 「入門」問「要結束導覽嗎？」時，按鈕順序和 Mac 對話框一樣：「結束導覽」在前，預設的「繼續」在最後，快速點一下或按 Return 都會繼續導覽，按 Esc 也會繼續。按鈕離卡片邊緣的距離和離上下邊一樣，視窗很窄時，問題的文字會在按鈕上方換行，不再被截斷。
- 開啟「已固定分頁顯示為方塊」時，收藏在每個空間裡看起來都一樣。以前在固定方塊多的空間裡會變窄，在少的空間裡又變寬。現在收藏和固定方塊各按自己的數量排滿一行，每行最多按「每行收藏數」。([#730](https://github.com/ZigaoWang/zigzag/issues/730))
- 同時開啟「從螢幕邊緣拉出側邊欄」和「較短的浮動側邊欄」時，在其他 App 上拉出的側邊欄和視窗裡的浮動側邊欄一樣，是螢幕高度的三分之二，上下各留六分之一。以前它佔滿整個螢幕高度。([#732](https://github.com/ZigaoWang/zigzag/issues/732))
- 浮動迷你播放器頂部的網站名稱改成兩端圓形，和 Zigzag 其他帶文字的按鈕一樣，名稱離端點也稍遠一些。
- 在「設定 › 下載」中，關於規則順序的說明改為列表下方的一行，和「你的空間」下方的一樣，不再是列表裡單獨的一行。
- Mac 的聲音服務卡住時，Zigzag 播放提示音（例如按了一個什麼也不對應的快速鍵）不再卡死。提示音現在在背景播放，視窗照常可用。感謝 [Lakeland97](https://github.com/Lakeland97)。([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 網址列在頁面上方時，在側邊欄上滑動到另一個空間，它的頁面會從網址列下方滑入，和沒有標籤頁的空間一樣，上一頁、下一頁、網址和延伸功能都不會被擋住。 ([#731](https://github.com/ZigaoWang/zigzag/issues/731))
- 在空間之間滑動後放開，落定時不再閃一下：空白空間的字標不會再短暫變亮，側邊欄邊緣也不會留下一道陰影在最後突然消失。使用透明玻璃時，側邊欄的玻璃在落定時也不會再短暫變得更霧面。 ([#736](https://github.com/ZigaoWang/zigzag/issues/736))
- 用 ⇧⌘T 還原的分頁裡，Vimium、Dark Reader 等延伸功能又能用了。以前要關掉再重新開啟才行。取消固定已固定的群組或分割畫面時回來的分頁也一樣。([#738](https://github.com/ZigaoWang/zigzag/issues/738))
- 點一個休眠的分頁後馬上按 ⌘T 或 ⌘L，頁面重新載入時輸入的內容仍留在輸入框裡。以前載入時把游標放進自己輸入框的頁面會把鍵盤搶走。([#739](https://github.com/ZigaoWang/zigzag/issues/739))
- Mac 記憶體吃緊時，頁面連線到網站的過程中 Zigzag 不再卡住一秒多。之前它會讀取每個網站的憑證，和你選擇信任的憑證比對，而 macOS 的憑證服務可能讓它一直等；現在只讀取你選擇信任的網站的憑證。([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- 下載面板維持同一寬度，不再隨著每個下載變寬變高。長檔名在中間省略，長的狀態文字最多換成三行；下載多到放不下時，列表在面板內捲動。([#740](https://github.com/ZigaoWang/zigzag/issues/740))
- 下載檔案時，Dock 圖像上的進度列和下載面板只產生一次每個檔案的圖像，不再每秒向 macOS 要好幾次；「深色網頁」抓取頁面需要的樣式表時也不再卡住視窗。在忙碌或記憶體吃緊的 Mac 上，這兩者都可能讓 Zigzag 停頓片刻。 ([#716](https://github.com/ZigaoWang/zigzag/issues/716))
- 已開啟的收藏上的 × 的細邊，在 Zigzag 變成淺色或深色時也會跟著變。以前一直是第一次指向它時那個外觀的邊。
- 在「網站設定」中按住 Shift 點按百分比來輸入縮放比例時，輸入框會跟視窗的淺色或深色一致。以前在深色的 Mac 上用淺色空間（或反過來）時，它跟的是 Mac 的外觀。
- 在更新率高於 60 Hz 的螢幕上，播放影片或執行動畫時跟不上的網頁（例如 YouTube 的影片頁），現在點幾下或按幾下鍵後會穩定在 60 fps 左右，播放、暫停和進度列又能立刻回應。之前 Zigzag 只在捲動時檢查網頁，這類網頁對點按的反應會慢一秒甚至更久。跟得上的網頁仍以螢幕的完整更新率繪製，「說明 › 報告問題」會寫明每個網站被限制的原因。被限制在 60 左右的網頁即使正忙，也會馬上換到新的更新率，不必等到下一頁。 ([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- 在開發者模式中，在「網頁尺寸」旁的尺寸裡輸入一個大到不能當尺寸的數字（例如 1e20），Zigzag 不再當掉。它會變成最大的尺寸，和輸入 99999 一樣。感謝 [fatyzzz](https://github.com/fatyzzz)。([#743](https://github.com/ZigaoWang/zigzag/pull/743))
- 巢狀很深的 Markdown 檔案（引言、清單或強調超過 64 層）現在會在標籤頁裡以純文字開啟。以前，這樣的大檔案會讓 Zigzag 當掉。感謝 [fatyzzz](https://github.com/fatyzzz)。([#744](https://github.com/ZigaoWang/zigzag/pull/744))
- 有一列特別寬的 CSV 檔案（例如一列 10 萬個逗號），Zigzag 顯示它時不再佔用好幾 GB 記憶體。表格只顯示前 1,000 欄並會註明，「原始」中可以看到全部。感謝 [fatyzzz](https://github.com/fatyzzz)。([#745](https://github.com/ZigaoWang/zigzag/pull/745))
- 按鈕名稱較長的彈窗（例如德文或俄文）會完整顯示每個按鈕的文字：彈窗變寬，或者按鈕上下排列，主按鈕在最上面，「取消」在最下面。以前按鈕擠在一行裡，文字會疊在一起。
- 網站本身傳的是網頁，但頁面以純文字抵達分頁時（例如 Mac 從睡眠中喚醒後的 Microsoft Teams），現在會顯示網頁，而不是在帶行號、「自動換行」和「原始」的文字檢視器裡顯示它的 HTML。以前重新載入或重新啟動後，分頁仍然停在那段文字上。 ([#748](https://github.com/ZigaoWang/zigzag/issues/748))
- 在「移除固定網頁」「移除資料夾」「刪除即時資料夾」或「取消固定分頁」之後按 ⌘Z，即使這期間打開或闔上過資料夾、即時資料夾更新過，或有別台 Mac 同步來的變更，被移除的內容也會回到原來的位置。以前會提示空間或已固定分頁有了變化、無法復原，固定網頁就這樣不見了。
- 在固定的分割畫面上，「移除固定網頁」現在顯示為「移除 2 個固定網頁」，之後的提示也說移除了 2 個，因為兩個網頁都會被移除。以前兩處都說是 1 個。
- 空間編輯器開著時用鍵盤切換到別的空間，編輯器會關閉，並保留你在裡面做的變更。以前它會繼續為你離開的空間開著，按 Esc 可能會把你已經離開的新空間刪掉。
- 視窗較窄時，較寬的側邊欄會變窄，讓網頁至少留有 360 點寬；視窗再變寬時，側邊欄會回到你設定的寬度。以前在窄視窗裡，寬側邊欄可能只給網頁留下窄窄一條。
- 新空間總會得到一個其他空間名稱裡沒有的編號。以前刪掉一個空間後，新建的空間可能和已有的重名，例如出現第二個「空間 3」。
- 彈出式視窗現在也像分頁一樣，在相機、麥克風、位置和螢幕分享上遵循網站設定：設為「阻擋」的網站會被拒絕，設為「詢問」的網站會在開啟彈出式視窗的那個視窗裡詢問。先前彈出式視窗的頁面會繞過這些設定。
- Zigzag 重新讀取 iCloud 中的全部內容時，若有一項沒能取回，與 iCloud 同步不會再從這台 Mac 上移除已固定分頁、收藏或空間。先前那次讀取中缺少的內容都會被當作已在另一台 Mac 上移除。
- 某個 App 不再讀取其瀏覽器延伸功能傳來的內容時（例如卡住的密碼管理器），Zigzag 不會再因此卡住。Zigzag 會在背景傳送，並在等待的內容過多或該 App 傳來單則超過 1 MB 的訊息時結束連線，與 Chrome 一樣。
- 開啟「結束 Zigzag 時清除 Cookie」後，結束時沒來得及清除的 Cookie 會在下次啟動、任何頁面載入之前清除。先前它們會留下來。
- 一次點按或按鍵只允許頁面不經詢問開啟一個彈出式視窗。先前如果 WebKit 沒有把它們和點按關聯起來，頁面可以在之後的一秒內開啟任意多個。
- 啟動時如果 Zigzag 無法讀取存放你的空間和已固定分頁的檔案，它會告訴你、保留該檔案，並指向可以還原上次更新前備份的「設定 › 一般」。先前它會一聲不響地重新開始。
- 網站要求輸入名稱和密碼時，登入表單不會再出現在沒有自己網站的頁面上，例如空白的彈出式視窗。在未加密的 http 上，表單會像 Safari 一樣說明你的名稱和密碼將以未加密的方式傳送。
- 有可能還沒儲存的變更的頁面，例如正在寫的郵件或留言，在連結、重新載入、⌘W、關閉視窗或結束 Zigzag 要離開它之前，會先問「要離開此頁面嗎？」。選「留下」，頁面保持原樣。以前會直接離開，不會詢問。不詢問的頁面仍然立即關閉，睡眠中的分頁從不詢問。
- 在私密 Zigzag Mini 中縮放網頁，不再為網站儲存縮放比例。和私密視窗一樣，只在這個網頁開著時有效。
- 可以用鍵盤開啟網站設定了：「顯示」›「網站設定…」和命令列裡的「網站設定…」會為前面的網頁開啟它。
- 在設定裡按 ⌘F 會跳到「搜尋設定」，無論鍵盤焦點在哪裡。以前可能會在設定下面的空白網頁上開啟搜尋列。
- 命令列裡的「設定…」會開啟你輸入的那一項，例如 privacy 或 shortcuts。以前總是開啟「一般」。
- 英文裡的數量在 1 時也寫對了，例如 1 site 而不是 1 sites。
- Mac 開啟了「減少動態效果」時，「設定」›「外觀」裡的「減少動態效果」顯示為開啟，並用一行說明原因。以前明明已經減少了動態效果，卻顯示為關閉。
- 書籤網頁的「全部在分頁中開啟」可以用 ⌘Z 一步還原，和側邊欄裡的固定資料夾一樣。
- 為下載選擇資料夾或 App 時，會以表單形式出現在所在視窗上，其他視窗照常可用。以前在關閉前會擋住所有視窗。

## [0.10.5] - 2026-12-10

### 修正
- 網站中有自己圖示的部分，例如 nytimes.com/athletic 上的 The Athletic，圖示只歸它自己使用：打開它不會再改掉這個網站其他收藏和標籤頁的圖示，The New York Times 和 The Athletic 各自保留自己的圖示。 ([#734](https://github.com/ZigaoWang/zigzag/issues/734))
- 點按在網頁內完成工作的延伸功能按鈕時，例如 Zotero Connector 將網頁儲存到 Zotero，不會再同時打開該延伸功能的設定頁面。 ([#735](https://github.com/ZigaoWang/zigzag/issues/735))
- 在頁面上按 ⌘← 和 ⌘→ 又只後退或前進一頁了，之前在 GitHub 等網站上會一次走兩頁。自己使用這兩個鍵的頁面現在會收到它們，和 Safari 一樣。感謝 [henrikbroselid](https://github.com/henrikbroselid)。([#709](https://github.com/ZigaoWang/zigzag/issues/709))
- 在裝有 Safari 26 之前版本的 Mac 上登入 Slack，不再顯示瀏覽器不受支援。Slack 會拒絕這些版本，所以現在 Slack 的頁面會被告知 Zigzag 是 Safari 26。感謝 [Br04lkv4m](https://github.com/Br04lkv4m)。([#708](https://github.com/ZigaoWang/zigzag/issues/708))
- 擴充功能設定的代理伺服器，現在在你關閉或移除該擴充功能時立即失效，即使它這次還沒啟動。先前，頁面會一直經過這個代理伺服器，直到重新啟動 Zigzag。([#647](https://github.com/ZigaoWang/zigzag/issues/647))
- 延伸功能在收聽分頁時，如果 macOS 的音訊服務不再回應，延伸功能的擷取現在會在幾秒後結束並釋放 WebKit 的聲音，而不是一直開著。感謝 [Lakeland97](https://github.com/Lakeland97)。([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 朗讀文字的擴充功能不會再在 macOS 語音服務沒有回應時讓 Zigzag 卡住：幾秒後擴充功能會收到朗讀失敗的通知，下一次朗讀會改用新的語音。 ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 把連結轉交給 aria2 這類服務的下載規則，不再傳送 Zigzag 只是從網址裡猜出來的檔案名稱；以前網址裡沒有名稱的檔案會被存成 UUID 或一串雜湊。像 aria2 的 out 這樣只有 {filename} 的參數，在名稱是猜的時候會被省略，服務就會用網站提供的名稱。網站隨檔案傳來的名稱會照常傳過去；只有一個權杖而且沒有值的參數（例如 {referrer}）也同樣會被省略；轉交還在進行時再點一次的下載只會轉交一次。感謝 [Lakeland97](https://github.com/Lakeland97)。([#714](https://github.com/ZigaoWang/zigzag/issues/714))
- 關閉分頁或分頁進入休眠時，如果 macOS 的「螢幕使用時間」在釋放網頁時出了問題，Zigzag 不會再偶爾結束。
- Zigzag 給延伸功能 API 加入的常數（例如 `chrome.scripting.ExecutionWorld`）在延伸功能執行期間會一直保留。以前 Bitwarden 的背景在某些啟動時找不到它們，還沒來得及把指令碼加到網頁裡就停下了。 ([#638](https://github.com/ZigaoWang/zigzag/issues/638))
- AI 應用程式列出你的標籤頁時，不再包括你在 Zigzag 中打開的檔案，以及「設定」「瀏覽記錄」等 Zigzag 自己的頁面：檔案的位址會透露 Mac 的使用者名稱和檔案夾名稱。AI 應用程式只能看到網站。 ([#633](https://github.com/ZigaoWang/zigzag/issues/633))
- 用 SingleFile 這類延伸功能儲存的網頁能下載完成了。以前儲存可能停在 0 KB，延伸功能一直在等。([#623](https://github.com/ZigaoWang/zigzag/issues/623))

## [0.10.4] - 2026-12-06

### 修正
- 開啟「深色網頁」後，本來就是深色的網站，例如深色主題下的 YouTube 和 Twitch，會保持原樣，不再被重複調暗；之前重複調暗會在它們的面板和影片上蓋一層灰色方塊。感謝 [miateo](https://github.com/miateo) 查明原因。([#712](https://github.com/ZigaoWang/zigzag/issues/712))
- 沒有開啟的視窗時，從已安裝的網頁 App、Zigzag Mini、AppleScript 或 AI App 在新視窗中打開連結，不會再取代 Zigzag 為下次保留的分頁。沒有開啟的視窗時，它們現在會像 ⌘N 一樣，先恢復你儲存的視窗。
- 滑動時用點按或快速鍵切換空間，頁面上不再留下某個空間的畫面。([#713](https://github.com/ZigaoWang/zigzag/issues/713))
- 分割顯示裡有已固定分頁或收藏時，⌘Z 和一般分頁一樣好用：關閉或解除安裝那個網頁後，復原會讓它回到另一個網頁旁邊；復原「以分割顯示開啟」也不會再留下開啟的網頁。

## [0.10.3] - 2026-12-03

### 修正
- 其他 App 在前面時，在「指揮中心」或 App Exposé 中按一下 Zigzag 的視窗，它會立即來到前面。先前，另一個 App 的視窗會先在它上面閃現一下。([#654](https://github.com/ZigaoWang/zigzag/issues/654))
- 擴充功能在聽某個分頁的聲音時，即使 macOS 的音訊服務不再回應，Zigzag 也不會再卡住：幾秒後擴充功能的擷取會結束並說明原因，分頁照常播放。如果 macOS 不允許 Zigzag 錄製聲音，提示會說明在哪裡開啟。感謝 [Lakeland97](https://github.com/Lakeland97)。([#664](https://github.com/ZigaoWang/zigzag/issues/664))

## [0.10.2] - 2026-12-01

### 修正
- 打開分頁或重新打開關閉的分頁時，Zigzag 不再卡住轉圈。先前每個新分頁都會各自啟動一份 WebKit 背景元件並一直保留，所以分頁越開越慢，時間久了 Mac 上的其他 App 也可能卡住。([#653](https://github.com/ZigaoWang/zigzag/issues/653))

## [0.10.1] - 2026-11-29

0.10.0 的修正：上一頁與下一頁的滑動重新變得流暢，不再卡頓、閃爍或顯示空白名稱；「瀏覽記錄」選單中每個頁面只顯示一次。

### 修正
- 開始滑動返回開啟頁面的標籤頁時，Zigzag 不再卡頓片刻：頁面圖片在拍下時就在背景繪製好，尚未準備好時顯示頁面的顏色、圖像和名稱。([#619](https://github.com/ZigaoWang/zigzag/issues/619))
- 向後或向前滑動時，不再閃現剛離開的頁面，也不再顯示要前往頁面的舊圖片：圖片是你上次看到的樣子，並會一直顯示到那一頁在你離開的位置繪製完成。([#621](https://github.com/ZigaoWang/zigzag/issues/621))
- 滑動時顯示頁面名稱的面板在名稱較長時不再是空的，而是截短顯示。
- 一次滑動中越過返回的位置、退回去再越過時，每次都會顯示頁面名稱並讓上一頁變亮，不再只有第一次才有。
- 「瀏覽記錄」選單每天每個頁面只列一次，顯示標題和圖像，略過重新導向和登入頁面，不會再整排同一個無標題網站。每天的列表最後有「顯示瀏覽記錄」，選單打開時也不再等待讀取瀏覽記錄。 ([#622](https://github.com/ZigaoWang/zigzag/issues/622))
- 在淺色和深色空間之間滑動切換，現在一氣呵成：每個空間的標籤頁從頭到尾都保持自己的顏色，放開前深色空間裡的標題不會再消失，視窗的顏色也會隨著手指從一個空間漸變到下一個。
- 滑動到另一個空間時，它的頁面會和標籤頁一起滑進來，不再在放開前一直顯示空白頁；頁面繪製好後會直接換成真實頁面，不會閃一下。列表從指標下面滑過時，標籤頁也不會再反白或彈出預覽。
- 「透明度」拉到最大時，「透明」玻璃透出桌面的顏色，但會模糊處理，其他視窗的文字不會在側邊欄文字底下看得清；空間的顏色也只疊一次，不再疊兩次。
- 「透明」玻璃在使用電池時也保持透明，和 macOS 本身的半透明側邊欄一樣。只有低耗電模式下才會顯示為「霧面」，空間編輯器會在「玻璃」下方說明。

## [0.10.0] - 2026-11-29

「與 iCloud 同步」讓你的空間、已固定的分頁、收藏和設定在每台 Mac 上保持一致，從螢幕邊緣叫出的側邊欄可以在旁邊預覽網頁。Zigzag 也新增了十一種語言，「相容模式」用一個開關就能關閉可能讓網站出問題的功能，下載規則也可以轉交下載好的檔案。

### 新功能
- 「設定 › 一般」新增「與 iCloud 同步」：你的空間、個人資料、已固定的分頁、資料夾、收藏、即時資料夾和設定會在登入同一 iCloud 的每台 Mac 上保持一致，存放在你自己 iCloud 的私人資料庫裡。開啟的分頁、瀏覽記錄、網站資料和延伸功能留在各自的 Mac 上，密碼仍透過 iCloud 鑰匙圈同步。開啟它時，這台 Mac 的資料庫會與 iCloud 裡的合在一起：兩邊都有的內容以較新的修改為準，不經詢問不會移除任何內容，並且會先存一份備份。「設定」會顯示上次同步的時間，例如「上次同步：5 分鐘前」。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 從螢幕邊緣叫出的側邊欄可以預覽網頁：把指標停在分頁上，它的網頁就會出現在側邊欄旁邊，蓋在你正在用的 App 上面，在分頁之間移動時也會一直顯示。只要指標還在面板上，它就會一直顯示；面板消失或按下 Esc 時，它會收起。休眠的分頁只顯示名稱，仍保持休眠；按一下它的列或卡片，就會在 Zigzag 裡切到這個分頁。感謝 [Lakeland97](https://github.com/Lakeland97)。([#365](https://github.com/ZigaoWang/zigzag/issues/365), [#534](https://github.com/ZigaoWang/zigzag/pull/534))
- Zigzag 現在支援日文、韓文、德文、法文、義大利文、西班牙文、巴西葡萄牙文、俄文、荷蘭文、波蘭文和土耳其文，用詞和 Apple 在各語言的 macOS 和 Safari 中一致。它會跟隨 Mac 的語言，也可以在「設定 › 一般 › 語言」裡選擇。
- 「相容模式」是「網站設定」裡「此網站」的第一列，給無法正常使用的網站用：一個開關就能在這個網站上關閉延伸功能、廣告阻擋、Cookie 彈出式視窗和已隱藏的元素，關閉後你之前對它們的選擇都會恢復。開啟時「網站設定」會顯示為強調色，「設定 › 隱私 › 網站權限」也會列出它。感謝 [Lakeland97](https://github.com/Lakeland97)。([#497](https://github.com/ZigaoWang/zigzag/issues/497))
- 下載規則可以轉交檔案，而不是網址：把「轉交」設為「檔案」，Zigzag 會先用網頁的登入狀態下載，再把儲存好的檔案交給 App、指令碼或服務。連結仍然轉交網址；轉交檔案時，範本可以用 {file} 或 {file_url} 取得儲存的檔案。感謝 [Lakeland97](https://github.com/Lakeland97)。([#529](https://github.com/ZigaoWang/zigzag/issues/529))
- 下載規則可以用 {file_raw} 把儲存好的檔案本身傳送給服務，所以「傳送到 rTorrent」現在會交出 .torrent 檔案，也能用於私人 Tracker。服務的使用者名稱和密碼儲存在鑰匙圈裡，而不是寫在網址中。感謝 [Lakeland97](https://github.com/Lakeland97)。([#550](https://github.com/ZigaoWang/zigzag/pull/550))
- 即時資料夾的選單最上方會顯示上次更新的時間，例如「5分鐘前更新」，正在取得時顯示「正在更新…」，選單開著時也會隨之變化。資料夾檢查新頁面時，圖示角落的標記會顯示一個轉動的圓環，就像「郵件」檢查信箱時那樣。
- 「新增即時資料夾」和「編輯即時資料夾」會先詢問來源，選單與輸入欄位對齊，下方會說明資料夾會顯示什麼，以及每 30 分鐘檢查一次（低耗電模式下每小時一次）。這裡會顯示資料夾自己的圖示，和側邊欄裡一樣，按一下圖示就能更換。名稱留空時會顯示將使用的名稱，GitHub 不可能有的使用者名稱會被標出。
- 「設定 › 外觀 › 指向連結時顯示連結網址」：關閉後，指向連結時網頁角落不會再顯示連結網址，瀏覽器視窗、Zigzag Mini、Web App 和分頁概覽都一樣。感謝 [sarekhamri](https://github.com/sarekhamri)。([#537](https://github.com/ZigaoWang/zigzag/issues/537))
- 「設定 › 外觀 › 較短的浮動側邊欄」：側邊欄隱藏時，浮現在網頁上的側邊欄高度是視窗的三分之二，上下各留出六分之一，視窗按鈕留在它旁邊的列裡。停靠的側邊欄不變。感謝 [sarekhamri](https://github.com/sarekhamri)。([#538](https://github.com/ZigaoWang/zigzag/issues/538))
- 「設定 › 外觀 › 已固定分頁顯示為方塊」：不在資料夾裡的已固定分頁會以方塊顯示在收藏下方，和收藏在同一個格狀排列裡，中間隔一條細線；打開、卸載、選單和拖移都和它們的列一樣。資料夾和裡面的網頁仍然是列。感謝 [sarekhamri](https://github.com/sarekhamri)。([#539](https://github.com/ZigaoWang/zigzag/issues/539))
- 「設定」裡的長列表現在像「網站權限」一樣收合成方框：「鍵盤快速鍵」的每個選單、每條下載規則（儲存的回答在裡面）、每類功能旗標，以及超過三項時的「開發者模式中的網站」「受信任的憑證」和「網頁尺寸」。「搜尋設定」仍會展開符合項目所在的方框。感謝 [Lakeland97](https://github.com/Lakeland97)。([#536](https://github.com/ZigaoWang/zigzag/issues/536))
- 「網站權限」本身的搜尋和「搜尋設定」現在也能依權限和選擇找網站：輸入「相機」「通知」或「阻擋」，就能看到做了這個選擇的每個網站，各自在網站名稱下面。感謝 [Lakeland97](https://github.com/Lakeland97)。([#532](https://github.com/ZigaoWang/zigzag/issues/532))
- 「瀏覽記錄」的搜尋不分重音和大小寫，能依任意順序找到每個詞並標出來，也不會把符合的結果藏在疊起來的一組裡；一天的每個時段只有一個標題，同一網站的兩個頁面仍是兩列，列表還能回應方向鍵、Delete、⌘Return、⌘F，以及能移除整個網站的右鍵操作。
- 在觸控顯示器或並行 iPad 上，手指開啟的選單列更高，點一下小按鈕的緊鄰處就會按到它，在選取的多個分頁之一上觸碰並按住會把它們一起帶走，手指也更容易抓住側邊欄的邊緣。
- 新設定「設定 › 分頁 › Vim 按鍵」，預設關閉：⌃J 和 ⌃K 在側邊欄裡上下移動，⌃H 和 ⌃L 前往上一個和下一個空間，⌥⌘ 加方向鍵照常可用。指令列開啟時，⌃J 和 ⌃K 在它的清單裡移動。感謝 [Laughing0900](https://github.com/Laughing0900)。([#567](https://github.com/ZigaoWang/zigzag/issues/567))

### 變更
- 雙指輕掃回到上一頁或前往下一頁更順暢了，滑動距離更短或輕輕一撥就能觸發，頁面不會上下漂移，也不會錯位，在分頁、分割顯示和 Zigzag Mini 中都一樣。
- 「關於 Zigzag」裡的「你的 Zigzag 卡片」重新畫成了一張真正的卡片：名字更大，「自」後面帶月份和年份，Z 壓印在角上，質感可選霧面玻璃、珠光箔、陽極氧化石墨和亞麻紙，每種的名稱寫在色樣旁邊。「儲存為圖片」和「分享」會產生 2400 × 1500 的圖片，卡片放在相配的背景上。
- 「輔助說明 › 報告問題」現在會記下伺服器 10 秒內沒有回應、或 30 秒後仍什麼都不顯示的網頁，包括網站和每一步花了多久，以便分清失效的網站和緩慢的網站。私密瀏覽視窗不會記下任何內容。([#548](https://github.com/ZigaoWang/zigzag/issues/548))
- 滑動返回和前往的樣子現在和 Mac 的其他地方一致：網頁隨手指滑到一邊，露出上一頁的畫面，畫面越露越亮，網頁邊緣帶著柔和的陰影；前往時，下一頁從右邊滑到目前網頁上方。觸發距離還是原本那麼短，放開後網頁會立刻一下滑完剩下的路，載入時上一頁會佈滿視窗，列中也會顯示它的名稱，再慢的網頁也不會讓滑動卡在半路。一到放開就能返回的位置，上一頁會隨著觸控式軌跡板的輕震變亮、落到定位，並顯示它的名稱。打開 Zigzag 後還沒看過的網頁會顯示它的顏色、圖像和標題。開啟「減少動態效果」時，網頁會在原地淡入淡出。
- 「全螢幕影片填滿」選取「整個螢幕」時，指標移到最上方不會再叫出網址列蓋住影片，和 Safari、Chrome 一樣。按 Esc 照樣會結束，⌘L 和 ⌘T 會在輸入時叫出網址列，⌘F 照樣在頁面中尋找。([#462](https://github.com/ZigaoWang/zigzag/issues/462))

### 修正
- 網頁上開啟 Zigzag Mini 時，在變暗的網頁上捲動不會再把後面的網頁捲走。感謝 [Lakeland97](https://github.com/Lakeland97)。([#531](https://github.com/ZigaoWang/zigzag/pull/531))
- 允許網站存取這台 Mac 上的 App 之前的說明，現在按順序寫清楚了：先開啟這個設定，再在「網站設定」裡開啟每個網站，關閉這個設定會停止所有網站。感謝 [Lakeland97](https://github.com/Lakeland97)。([#533](https://github.com/ZigaoWang/zigzag/issues/533))
- 在「設定」中，標題旁有按鈕或搜尋欄位的清單，例如「網站儲存的資料」或「轉交下載和連結」，不會再緊貼在這些控制項下方，與其他標題下方保留相同的間距。感謝 [Lakeland97](https://github.com/Lakeland97)。([#527](https://github.com/ZigaoWang/zigzag/issues/527))
- 「設定」開啟得更快了。每個部分在第一次開啟時才產生，收合的方框在展開或被搜尋時才產生，所以在「一般」開啟「設定」時不會再產生「下載項目」「鍵盤快速鍵」或「開發者」。感謝 [Lakeland97](https://github.com/Lakeland97)。([#536](https://github.com/ZigaoWang/zigzag/issues/536))
- 「設定」在「個人資料」開啟時，如果有許多已不在列表中的個人資料留下的資料，不會再凍結：超過三個後，它們會收合成一個寫明數量的方框。
- 翻譯過的網頁在變化時仍保持翻譯：捲動時載入的貼文和留言、網頁更新的文字，以及像 Reddit 這樣不重新載入的網站的另一個頁面，都會隨到隨譯，長網頁也會一直翻譯到底，而不是中途停下。
- ⇧⌘T 可以找回用 ⌘W 關閉的已固定分頁：它會在原來的列裡重新載入，回到當時的網頁和瀏覽記錄。感謝 [Lakeland97](https://github.com/Lakeland97)。([#549](https://github.com/ZigaoWang/zigzag/issues/549))
- 解鎖 Mac 後，Zigzag 的視窗會立即照原樣顯示。全螢幕時螢幕不會再先黑一下，在視窗中時後面的視窗也不會再短暫透出來。
- 和其他 Mac App 一樣，按住即可打開選單，滑到某個項目上放開就能選取它：在分頁、收藏、資料夾、空間或側邊欄上按住右鍵或按住雙指按一下，或按住選單按鈕，例如側邊欄的 +、… 按鈕或下拉式選單，選單現在會在按下時就打開。在標題列裡對側邊欄的「上一頁」或「下一頁」按右鍵，又會打開它的列表了。
- 在已固定的網頁或收藏上按 ⌘T 再按 ⌘W，會像在一般分頁上那樣回到它，而不是回到列表裡的某個分頁。
- 網頁不會再在 window 上找到 `browser` 這個名稱，與 Chrome 和 Safari 一致，所以檢查它的網站不會再把 Zigzag 當成延伸功能的頁面。感謝 [Lakeland97](https://github.com/Lakeland97)。([#551](https://github.com/ZigaoWang/zigzag/issues/551))
- 關閉一個已固定的網頁後又取消了它的固定，這時按 ⇧⌘T，它會回到新分頁開啟的位置，而不是分頁的最上方。
- 顯示過 AI App 視窗後，從螢幕邊緣叫出的側邊欄不會再帶著那個視窗的分頁出來；它一律是你自己某個視窗的側邊欄。
- 側邊欄上「下載項目」按鈕的下載進度環，在任何空間顏色上都很容易看清：圓環更粗，下面有一圈看得見的底軌，顏色也和側邊欄明顯區分開。([#564](https://github.com/ZigaoWang/zigzag/issues/564))
- 在螢幕邊緣的側邊欄旁邊或在 Zigzag Mini 裡檢視的網頁，不會再進入休眠、留下一個空白頁；如果仍然休眠，會顯示它的名稱卡片。
- 按一下從螢幕邊緣叫出的側邊欄後，它會回應選單列的按鍵：⌘W 關閉反白的分頁，⌘R 就地重新載入它，⌘L 則會像 ⌘T 一樣把視窗帶到前面來編輯網址。在旁邊網頁裡按下的鍵屬於那個網頁，所以 ⌘W 會把網頁收起。側邊欄的「下載項目」按鈕會在面板裡打開列表，+ 裡的「新增資料夾」、「新增即時資料夾」和「新增空間」也都在面板裡完成，不會把視窗帶到前面。指標移向某一列的途中，旁邊的網頁不會再收回去；「設定」、「瀏覽記錄」和「封存」現在也像其他網頁一樣顯示在那裡。感謝 [Lakeland97](https://github.com/Lakeland97)。([#558](https://github.com/ZigaoWang/zigzag/issues/558))
- 螢幕邊緣的側邊欄旁展開著網頁時切換空間，這個網頁會立即交還給它的分頁，側邊欄在新空間上也保持展開。切換後馬上停住指標，不會再把你剛離開的空間裡的網頁叫出來。([#556](https://github.com/ZigaoWang/zigzag/issues/556))
- 透過隱藏框架交出檔案的 Web App，例如飛書文件的「下載為 Word、PDF 或 Markdown」，匯出時又能儲存檔案了，不會再沒有反應。再按一次後的第二次匯出也能完成，Zigzag 擋下的下載一律會提示。開啟「下載檔案前先詢問網站」時，它會先詢問，和網頁自己的下載一樣。([#535](https://github.com/ZigaoWang/zigzag/issues/535))
- 透過「與 iCloud 同步」在另一台 Mac 上更改的設定，現在會立即生效，不用等到重新啟動：相容模式會在該網站上關閉延伸功能，並顯示在「網站設定」裡；廣告阻擋、深色網頁、側邊欄和網址列的位置、網頁縮放、鍵盤快速鍵、視窗間分享的分頁、網站圖像和開發者工具也都會跟著更新。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- Zigzag 打開較舊的資料庫副本時（例如從時光機還原的副本），「與 iCloud 同步」現在會先把這份副本存成備份，再從 iCloud 將它更新；訊息也會直接說明這一點，並提供「在 Finder 中顯示」，不再聽起來像是你的資料庫被覆寫了。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 開啟「與 iCloud 同步」且有數千個已固定的分頁時，Zigzag 在儲存同步內容的過程中不會再每隔幾秒卡頓一下。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- iCloud 裡的資料庫副本被重設後，即使是傳送變更時先發現了重設，「與 iCloud 同步」現在也會把這台 Mac 的資料庫重新與它合在一起，而不會關閉同步並說資料庫已在另一台 Mac 上被移除。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 使用「與 iCloud 同步」時，時鐘調快的 Mac 不會再在兩台 Mac 同時編輯時每次都勝出：以 iCloud 的時鐘為準，較晚的編輯勝出。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 使用「與 iCloud 同步」時，如果設定加起來對 iCloud 來說太大，例如數千個網站的樣式、深色網頁和圖像，現在會在「上次同步」下方說明，而不會在什麼都沒上傳時仍顯示「上次同步」。已固定的分頁和空間會繼續同步，其他 Mac 的設定也照常傳來。某個已固定的分頁對 iCloud 來說太大時，「設定 › 一般」也會提示。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 重新開啟「與 iCloud 同步」後，在 Zigzag 仍在讀取 iCloud 時固定的網頁，不會再從側邊欄消失幾分鐘。([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 設定自動代理設定指令碼的延伸功能（例如 Hotspot Shield 連線時就會這樣做），現在會被告知 Zigzag 拒絕了它，而不會以為代理伺服器已經設定好，你的網頁卻沒有經過它。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 快速輕掃回到上一頁或前往下一頁時，觸控式軌跡板又會有觸覺回饋：在放開就會回到上一頁或前往下一頁的那一刻震動一次，快速一撥也一樣。如果手指在滑滿距離前停下，這時放開會彈回原處，與 Safari 一致。用手指在觸控螢幕上輕掃沒有觸覺回饋，網頁可能還要自己處理這次輕掃時也沒有。
- 側邊欄隱藏並滑出蓋在網頁上時，從它打開選單不會再讓側邊欄收回、只留下選單浮在網頁上。側邊欄會一直保持滑出，直到選單關閉；如果指標不在側邊欄上，它才會滑回去。
- 在分頁概覽的搜尋裡輸入時，或在忙碌的 Mac 上回到正在顯示「設定」的視窗時，Zigzag 不會再卡住一秒或更久。
- 輕掃回到上一頁或前往下一頁時更緊跟手指，即使在忙碌的網頁上也更順暢；開啟很多分頁時，Zigzag 也不會再每分鐘停頓一下。
- 在網頁中輸入後按 ⌘Z，不會再偶爾讓 Zigzag 結束。
- 空間的已固定分頁收合時，只顯示已載入的網頁。用 ⌘W 或它的 × 關閉的已固定分頁會保留它的列，直到指標離開側邊欄，這樣指標下方不會有東西移動；休眠的或自 Zigzag 重新開啟後沒有載入過的已固定分頁不再顯示。闔上的資料夾下的網頁也一樣。([#576](https://github.com/ZigaoWang/zigzag/issues/576))
- 網頁未載入的已固定分頁、已固定方塊和收藏不再變暗，圖示外面會有和未載入分頁一樣的虛線圈；側邊欄、浮動側邊欄和從螢幕邊緣叫出的側邊欄裡都是這樣。([#577](https://github.com/ZigaoWang/zigzag/issues/577))
- 空間名稱旁邊的個人資料名稱只在你的空間分屬多個個人資料時顯示，所以刪除一個有自己個人資料的空間後它就會消失；按一下它會打開「設定 › 個人資料」。收合已固定分頁的箭頭與空間名稱在同一高度。([#578](https://github.com/ZigaoWang/zigzag/issues/578))
- 側邊欄裡的網址與下面各列從同一個左邊緣開始。([#587](https://github.com/ZigaoWang/zigzag/issues/587))
- 左右滑動前往和返回不會再卡住了。剛開始滑時頁面緊跟手指。在放開就會前往或返回的那一刻放開手指、Mac 卻漏掉了這個動作，下次碰觸控式軌跡板時照樣會前往或返回，不會一直停在螢幕上；返回之後馬上捲動，也不會再閃一下舊頁面。([#579](https://github.com/ZigaoWang/zigzag/issues/579))
- 小播放器現在只會在你真正在看的影片上出現，和 Chrome、Arc 一樣：有聲音地播放、有真正播放器那麼大、在畫面裡，而且是你自己點開的或已經播放一段時間的。x.com 這類動態中靜音自動播放的影片、淘寶這類購物網站上的小商品影片和連結預覽，在你切換分頁或離開 Zigzag 時不會再跳出小播放器。([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 在觸控螢幕上，輕點小播放器會顯示它的控制項目，再點一下會隱藏。([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 在講解影片頁這類有好幾個同樣大小播放器的網頁上，小播放器會顯示正確的影片，而不是一張黑色卡片；它無法顯示的影片會顯示網站名稱，控制項目照常可用。控制項目的淡入更柔和，底下的暗色也更淺。([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 從螢幕邊緣叫出的側邊欄旁邊的網頁，只要指標還在面板上就會一直顯示，移向「下載」、+ 或空間名稱的途中也不會收起。切換空間時它的位置也會保留，顯示新空間的空白頁，直到你把指標停在新空間的某個分頁上。感謝 [Lakeland97](https://github.com/Lakeland97)。([#556](https://github.com/ZigaoWang/zigzag/issues/556), [#572](https://github.com/ZigaoWang/zigzag/pull/572))
- Mac 上的文字檔，例如 README.md、.txt 或記錄檔，中文、日文、箭頭等字元會正常顯示，不再像「ç®€ä½“」這樣變成亂碼。和 Chrome 一樣，UTF-8 檔案會以 UTF-8 讀取。
- 在觸控顯示器上，手放下時第一根手指即使稍微上下移動，兩根手指橫掃網頁也能返回或前往，不會再讓網頁上下捲動。第二根手指晚一點落下、全螢幕，以及 YouTube 這類網頁上都每次有效；這類網頁只在能往那個方向捲動的地方才接管橫掃。起手是上下滑的，照常捲動。「輔助說明 › 回報問題」現在也會列出你在網頁上最近五次觸控手勢是如何辨識的，不含任何網址。([#581](https://github.com/ZigaoWang/zigzag/issues/581))
- Mac 設為永遠顯示捲軸時（例如接了滑鼠），深色網頁上顯示的是和 Safari 一樣的 Mac 內建細深色捲軸，右邊不再有一條寬寬的淺灰色帶子。
- 入門指南圈出要點按的地方時，圓環會貼合它的圓角，在側邊欄邊緣也是如此。
- 用 ⌘Z 或 ⇧⌘T 找回的標籤頁再按 ⌘W 關閉，會像新標籤頁那樣回到你原本所在的標籤頁，而不是跳到別的標籤頁。([#601](https://github.com/ZigaoWang/zigzag/issues/601))
- 全螢幕時，在佔滿螢幕的影片上方落下的列現在是不透明的，網頁自己的標題不會再透出來或撞上列裡的按鈕，影片的「進入全螢幕」按鈕也會移到列下方。全螢幕網頁上方不會再留著側邊欄按鈕：在觸控顯示器上，輕點頂部角落會讓它出現一會兒，和在視窗裡一樣；在視窗裡，它的底襯現在會順著視窗的圓角。
- 向後或向前滑動時，頁面滑開後露出的又是要前往的頁面的畫面，而不是你剛才所在的頁面。([#611](https://github.com/ZigaoWang/zigzag/issues/611))

## [0.9.6] - 2026-11-27

0.9.5 的修正：WebKit 的網路處理程序結束後登入狀態仍在、Bitwarden 的「使用生物辨識解鎖」、會設定鬧鐘的延伸功能、全螢幕影片被網站自己的列蓋住、⌘T 之後馬上 ⌘W、拼音切換到英文，以及讓 Mac 圖形處理器一直忙碌的透明視窗。

### 修正
- 拼音輸入到一半切換到英文時，字母之間不再留下空格，網頁和網址列裡都是，與 Chrome 一致。
- 玻璃選為「透明」的空間，在 Zigzag 什麼都沒做時（即使是空白頁或「設定」）不會再讓 Mac 的圖形處理器一直忙碌。之前 macOS 每一格畫面都要重畫整個視窗和它的陰影，現在只在有變化時才重畫。更新卡片的進度列在隱藏時也不會再繼續滑動。
- 網址列放在頁面上方、空間設為透明時，播放影片不再讓 Mac 的圖形處理比關閉網址列時忙得多。視窗的玻璃現在只留在側邊欄後面，而不是整個視窗。
- 視窗靜止不動時，不會再讓 Mac 的圖形處理器一陣一陣地忙碌：之前有不改變目前空間的變化（例如網站的新圖示）或電池回報電量時，整個視窗都會從它的顏色漸變到同樣的顏色。
- 關閉剛用 ⌘T 開啟的分頁，會像 Safari 和 Chrome 一樣回到你之前所在的分頁，而不是下面的那個。
- 空間的已固定分頁收合時，或在闔上的資料夾下顯示時，用 ⌘W 關閉已固定分頁不會再讓它的列從側邊欄消失：它會以未載入的狀態留在那裡，直到你切換空間，或再次展開或收合已固定分頁或那個資料夾。
- 要求顯示通知的網站（例如 Zoom 的網頁版）在要求時不會再因為指令碼出錯而無法使用。感謝 [Lakeland97](https://github.com/Lakeland97)。([#551](https://github.com/ZigaoWang/zigzag/issues/551))
- 在 Mac 記憶體不足時休眠了好幾個小時的分頁，醒來後不再登出 Azure DevOps、Microsoft 365 等網站：如果 WebKit 中儲存登入 Cookie 的部分停止了（記憶體吃緊時 macOS 可能會讓它停止），Zigzag 會在頁面載入前把它們放回去。結束後再開啟 Zigzag 繼續上次的工作階段，這些登入狀態也會保留。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- Bitwarden 的「使用生物辨識解鎖」現在能連上 Bitwarden App 了。之前 Zigzag 告訴 Bitwarden 它已經能和 App 溝通，所以 Bitwarden 從不申請，Zigzag 卻又不讓它連上 App。現在 Bitwarden 會申請，Zigzag 會詢問你是否允許。如果之前開啟過生物辨識，請在 Bitwarden 的設定裡把「使用生物辨識解鎖」關閉再開啟。感謝 [retorquere](https://github.com/retorquere)。([#484](https://github.com/ZigaoWang/zigzag/issues/484))
- 核准一個要求更多權限的延伸功能更新後，不會再事後收回你已允許的內容，例如 Bitwarden 為「生物辨識解鎖」與其 App 的連線。感謝 [retorquere](https://github.com/retorquere)。([#484](https://github.com/ZigaoWang/zigzag/issues/484))
- 在延伸功能還在啟動時移除個人資料，不會再導致 Zigzag 結束。
- 即使有休眠的分頁，iCloud 密碼也能在登入頁上設定好：要求休眠分頁的框架不再失敗，和 Chrome 一樣。
- The Marvellous Suspender 等會設定鬧鐘的延伸功能又能用了：設定鬧鐘現在會回傳 Promise，和 Chrome 一樣。
- 全螢幕播放的影片不再被網站自己的頂部列或側欄蓋住，例如 Bilibili。([#543](https://github.com/ZigaoWang/zigzag/issues/543))
- 在不顯示視窗按鈕的地方，上一頁、下一頁和重新載入按鈕前不再留出放視窗按鈕的空位，例如選單列落下之前的全螢幕。感謝 [Lakeland97](https://github.com/Lakeland97)。([#542](https://github.com/ZigaoWang/zigzag/issues/542))
- 「每行收藏數」設為「自動」時，收藏會平均分布在各列：一列能放四個時，六個收藏會排成兩列各三個，而不是四個加兩個。
- 選取的收藏在欄數變化時，頂部的邊會跟著方塊的寬度變化。

## [0.9.5] - 2026-11-25

可以匯出你的資料，隨時帶走一切；即時資料夾；拖動就能巢狀放置分頁；繁體中文介面；影片全螢幕留在瀏覽器裡；網址列可以自動隱藏；從螢幕邊緣拉出側邊欄；Zigzag 在每個網頁裡做的事更少，捲動更順暢；網頁以螢幕完整的 120 Hz 繪製；觸控操作更順手；從 Dia 匯入時會一併帶入已固定分頁；按住上一頁或下一頁按鈕就能瀏覽記錄；重新啟動後會保留登入狀態和 YouTube 的劇院模式；設定裡可以選取密碼管理器延伸功能。

### 新功能
- 從 Dia 匯入時，和 Arc 一樣也會帶入側邊欄。每個 Dia 個人資料的已固定分頁會固定在放書籤的空間中，分割顯示仍會並排，收藏也會保留。若選取「開啟的分頁」，這些分頁也會一併匯入，並在點選時才載入。再次匯入只會加入新的項目。([#511](https://github.com/ZigaoWang/zigzag/issues/511))
- 和 Safari、Chrome 一樣，按住上一頁或下一頁按鈕就能直接選取該方向的瀏覽記錄。可以滑到要開啟的網頁再放開，也可以先放開再點選。側邊欄、網頁上方的工具列、分割顯示、Zigzag Mini 和網頁 App 都支援。在觸控式螢幕上按住按鈕，或按一下滑鼠右鍵，也會開啟同一個 Zigzag 選單。([#509](https://github.com/ZigaoWang/zigzag/issues/509))
- 「設定 › 分頁 › 全螢幕影片填滿」選取「整個螢幕」時，影片的全螢幕現在會留在瀏覽器視窗裡。視窗會進入自己的全螢幕空間，和「顯示 › 進入全螢幕」一樣，側邊欄和網址列會讓開；把指標移到最上方就能叫出網址列。在分割畫面中，影片只會填滿自己的窗格。按 Esc 會讓視窗回到原本的樣子，原本就在全螢幕的視窗會留在全螢幕。影片右上角的按鈕仍然可以讓它單獨全螢幕，和以前一樣。Web App、Zigzag Mini 和迷你播放器維持原本的全螢幕方式。感謝 [Lakeland97](https://github.com/Lakeland97)。([#462](https://github.com/ZigaoWang/zigzag/issues/462))
- 新增繁體中文介面。在「設定 › 一般 › 語言」選取「繁體中文」後，重新啟動 Zigzag 即可套用。感謝 [aliceric27](https://github.com/aliceric27)。([#505](https://github.com/ZigaoWang/zigzag/issues/505))
- 開啟「設定 › 外觀」中的「從螢幕邊緣拉出側邊欄」後，側邊欄可以在你正在使用的 App 上方拉出來，就像隱藏的 Dock 一樣。把指標推到側邊欄那一側的螢幕邊緣停一下，空間、收藏、分頁和正在播放的內容就會出現在那個 App 上方。點一下分頁、收藏或新增分頁，Zigzag 會像從 Dock 打開一樣來到前面並顯示它；把指標移開，側邊欄就會收回，原本的 App 仍在前面。螢幕角落、Dock 或幕前調度所在的那一側，以及通往另一台顯示器的邊緣都不會拉出側邊欄。預設關閉。感謝 [Lakeland97](https://github.com/Lakeland97)。([#363](https://github.com/ZigaoWang/zigzag/issues/363))
- AI App 可以在背景工作，螢幕上什麼都不顯示：開啟「設定 › 自動化 › 讓 AI App 在背景執行」（預設關閉，且需要同時開啟「允許 AI App 使用 Zigzag」）。它們會在自己的「AI App」個人資料中獲得一個隱藏視窗，看不到你的視窗和分頁；這個空間不會出現在你的側邊欄和空間列表中，你可以在「設定 › 個人資料」中刪除這個個人資料。兩個開關都開啟時，用 `--headless` 開啟 Zigzag 會只為它們執行，在你自己開啟之前不顯示 Dock 圖像和視窗，用完後會自行結束。這個個人資料拿不到你的任何東西：沒有儲存的密碼、登入資訊、憑證或通行密鑰，沒有你給網站的權限，不會套用你的下載規則，你設為在某個空間中開啟的網站也不會從這裡被送走，也連不到這台 Mac 上的 App，它的分頁不會進入你的封存。它們的網頁一開始就是靜音的，不能全螢幕蓋住你的螢幕，也不能寫入你的剪貼簿；下載的檔案放在它們自己的資料夾裡，不會出現在你的下載項目和 Dock 中。背景沒有人能回應網頁，所以網頁的對話框會被直接關閉，並告知 App。選單列中會有一個項目表明它們正在工作，並提供「顯示 AI App 視窗」（觀看它們工作）和「停止 AI App」。AI App 正在使用的分頁也不會再在使用時被休眠、封存或清除。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- 儲存網頁的延伸功能（`chrome.pageCapture`）現在可以用了：可以像在 Chrome 裡一樣，把分頁儲存為一個 MHTML 檔案，連同它的樣式、圖片和框架，Chrome 等瀏覽器能把它當作網頁開啟。只適用於延伸功能可存取的網站上的網頁；網頁載入的內容中，只有圖片、樣式表和字型會存進去，和 Chrome 一樣。感謝 [OnurrUgur](https://github.com/OnurrUgur)。([#488](https://github.com/ZigaoWang/zigzag/issues/488))
- 「檔案 › 匯出你的資料…」可以把你的空間、已固定分頁和收藏儲存成書籤檔案，Chrome、Safari、Firefox 等瀏覽器都能匯入，每個空間是一個資料夾，裡面的資料夾和網頁依側邊欄的順序排列。也可以儲存一份 Zigzag 備份，包括空間、資料夾、分割顯示、收藏、個人資料、網站設定和設定，需要的話還有開啟的分頁和瀏覽記錄；在這台或另一台 Mac 上按兩下備份檔案，或在匯入視窗中選取它，Zigzag 會先詢問再還原，已有的內容不會重複。密碼仍在「密碼」視窗中另外匯出。「設定 › 一般」和指令列中也找得到它。([#518](https://github.com/ZigaoWang/zigzag/issues/518))
- 網頁上方的網址列可以自動隱藏了。「設定 › 外觀 › 在網頁上方顯示網址列」現在有「關閉」、「自動隱藏」和「一律」三個選項，原本開啟的會維持「一律」。選擇「自動隱藏」時，向下捲動網址列會跟著網頁往上收起，網頁會使用它的空間；重新向上滑動、捲動到網頁最上方、將指標移到視窗頂端、按下 ⌘L，或在觸控螢幕上輕點它原本的位置，它就會回來。在網頁中輸入文字或網頁自行捲動時，它會保持不動，視窗按鈕也會跟著它一起收起和出現。分割顯示時，每個網頁的網址列會跟著各自的捲動。感謝 [Lakeland97](https://github.com/Lakeland97)。([#359](https://github.com/ZigaoWang/zigzag/issues/359))
- 即時資料夾，和 Arc 一樣。在側邊欄的 +、空間選單或資料夾選單中選取「新增即時資料夾…」，貼上訂閱來源的網址，或直接貼上網站網址，也可以選取一個 GitHub 列表（你開啟的提取要求、指派給你的議題或請你審查的提取要求）並輸入使用者名稱。資料夾會自動填入最新的網頁，每半小時在背景檢查一次，新網頁會帶一個圓點，開啟後就會消失。它的選單中有「全部標示為已讀」、「立即更新」和「編輯…」，無法取得訂閱來源時也會說明原因。把網頁拖出來，就會固定在你放下的位置。GitHub 列表只會顯示公開儲存庫，因為 Zigzag 不會為此登入 GitHub。
- 設定中的長列表可以收合了。「隱私 › 網站權限」中每個網站是一個方框，寫著網站名稱、有幾項設定和「忘記」，設定都在裡面；「延伸功能」中每個延伸功能是一個方框，帶著它的開關，網站存取和私密視窗的設定在裡面；「網站儲存的資料」中每個網站是一個方框，打開後是它的 Cookie 和快取，可以分別清除，清除前會先詢問，垃圾桶照樣刪除這個網站的全部資料。超過三個時方框預設收合；點一下，或按空白鍵或 →，就會打開，設定開著的期間會維持你留下的樣子。網站或延伸功能達到八個時，標題旁會有搜尋欄來篩選列表，「搜尋設定」也會打開符合項目所在的方框。感謝 [Lakeland97](https://github.com/Lakeland97) 的建議。([#368](https://github.com/ZigaoWang/zigzag/issues/368))
- 把分頁往右拖，就能巢狀放到上方的分頁下面，上方的分頁下面還沒有分頁也可以；往左拖就會移出來。拖動時的線會顯示它會落在哪一層。用鍵盤的話，「顯示 › 巢狀分頁」（⌃⇧→）把目前的分頁放到上方的分頁下面，「取消巢狀分頁」（⌃⇧←）把它移出來。感謝 [bkonia](https://github.com/bkonia) 的建議。([#523](https://github.com/ZigaoWang/zigzag/issues/523))
- 即時資料夾可以追蹤某個 GitHub 使用者自有儲存庫裡所有未關閉的議題或提取要求，不論是誰發起的，維護者的資料夾會隨新內容自動填滿。其他 GitHub 清單的名稱也寫清楚了：發起的提取要求、指派的議題、審查要求。
- 即時資料夾在側邊欄裡會顯示對應網站的圖像，GitHub 清單就顯示 GitHub 的圖像，角落有一個小的即時標記，一眼就能認出來。
- 按住滑鼠上的上一頁或下一頁鍵，會在指標旁列出該方向的瀏覽記錄，和畫面上的箭頭按鈕一樣。可以滑到要開啟的網頁再放開，也可以先放開再點選。快速按一下仍然只會前往一頁。感謝 [Lakeland97](https://github.com/Lakeland97) 的建議。([#515](https://github.com/ZigaoWang/zigzag/issues/515))
- 開啟「設定 › Zigzag Mini › 按住 Shift 點擊的連結在頁面中開啟」後，按住 Shift 點擊的連結會在 Zigzag Mini 裡開啟，就疊在你點擊的頁面上方，後面的頁面會變暗，而不是另開一個視窗。按 Esc、點擊變暗的頁面、按 ⌘W 或切換分頁就會收起；按「在獨立視窗中開啟」，同一個頁面會移到它自己的 Mini 視窗，不需要重新載入。預設為關閉，按住 Shift 點擊的行為和以前一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#481](https://github.com/ZigaoWang/zigzag/issues/481), [#501](https://github.com/ZigaoWang/zigzag/issues/501))

### 修正
- 英文網頁不會再因為列出多種語言而被誤判為印地語或馬拉地語；簡短的地名等文字也不會再讓 Zigzag 認錯語言。「系統設定 › 語言與地區」清單中的語言不會顯示翻譯提示，除非你已將該語言設為一律翻譯。([#510](https://github.com/ZigaoWang/zigzag/issues/510))
- 在觸控式螢幕上，雙指在網頁上左右輕掃又能前往上一頁或下一頁，箭頭、滑動距離和快速輕掃的手感都和觸控板一樣。之前網頁會跟著捲動。上下捲動和雙指縮放不變；地圖、輪播圖等可以左右滑動的內容仍會自行處理手勢。
- 和 Chrome 一樣，若 Zigzag 在啟動時接著上次繼續，就會保留 YouTube 的劇院模式，以及透過工作階段 Cookie 維持的登入狀態。若「啟動時」設為「開啟一個新視窗」，仍不會保留這些資料，私密瀏覽視窗也一樣。
- 在觸控式螢幕上，接連點選不同分頁，現在每個分頁都會正確選取。之前太快點到隔壁的分頁時，會被當成在同一個分頁上點兩下，誤觸重新命名。
- 在觸控式螢幕上，點一下分頁、收藏或側邊欄按鈕就和用滑鼠點一下相同，即使 macOS 沒有送出點按事件，連續快速點按也每次都有效。
- 在觸控式螢幕上，可像在 iPad 上一樣拖移分頁、固定網頁、資料夾、收藏和空間圓點。按住約三分之一秒就會拿起項目，稍微移動就能拖移。多停留一會兒才會開啟選單，不再妨礙拖移。拖移時清單不會在指下滑走；把分頁拖近清單頂端或底部時，越靠近邊緣，捲動就越快。
- 「設定 › 密碼 › 密碼管理器」會在 Zigzag 和「iCloud 密碼」後面列出已啟用的密碼管理器延伸功能，例如 Bitwarden 或 1Password。由延伸功能管理密碼時，勾選的是它，而不是 Zigzag。選取它會關閉 Zigzag 的「提示儲存密碼」和「填寫儲存的密碼」；選回 Zigzag 就會重新開啟。
- 在觸控式螢幕上，雙指滑動約 2 公分即可前往上一頁或下一頁，和觸控板的手感一樣，不用再滑兩倍遠。網頁剛好放得進視窗時，左右拖移也不會再讓整個網頁跟著滑動。
- 網頁現在會以螢幕完整的更新率繪製，在 ProMotion 螢幕上每秒最多 120 次，捲動和動畫跟 Chrome 一樣流暢。捲動較吃效能的網頁（例如已登入的 GitHub）時，網頁會穩定在 60，直到你前往另一個網站，不再忽快忽慢。開啟「設定 › 開發者 › 功能旗標 › Prefer Page Rendering Updates near 60fps」仍可讓所有網頁保持在 60。([#394](https://github.com/ZigaoWang/zigzag/issues/394))
- 分頁從休眠中喚醒時，會保留網站用來維持登入狀態的工作階段儲存空間（sessionStorage）。以前分頁一休眠就會遺失這些資料，切回分頁可能得重新登入並再次完成雙重驗證。分頁休眠時只會在記憶體中保留資料，而且只會交還給喚醒後第一個載入的網頁。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 在觸控式螢幕上，即使兩根手指沒有同時碰到螢幕，或一開始稍微斜著滑，雙指左右輕掃仍能前往上一頁或下一頁。之前通常只會捲動網頁。
- 「顯示所有分頁」（⇧⌘\）開關更流暢：網頁會更快縮成卡片，卡片就定位時也不再頓一下。開啟時要做的事變少了，總覽在兩次開啟之間會保持就緒，離開分頁時也會預先準備好它的預覽。
- 在觸控板上，雙指一開始往側邊滑動，就會顯示箭頭，網頁也會立刻跟著移動，讓你馬上知道會前往上一頁或下一頁。指標下可以左右滑動的輪播圖或地圖仍會自行處理手勢；上下捲動不會顯示箭頭。([#508](https://github.com/ZigaoWang/zigzag/issues/508))
- 登入欄位下方的已儲存登入選單，在你縮放網頁、調整視窗或分割畫面大小，或網頁自行移動欄位時，會一直跟在欄位下方；在用雙指放大的網頁上也會出現在正確的位置。以前它會停在剛打開的地方蓋住欄位，本來要點欄位卻可能填入一組登入資料。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 從 Dia 匯入時，每個 Dia 個人資料都會變成一個空間，名稱和 Dia 裡一樣，沒有書籤或固定分頁的也會建立；Dia 沒標明側邊欄分頁屬於哪個個人資料時，會放進你在 Dia 裡最後使用的那個。([#511](https://github.com/ZigaoWang/zigzag/issues/511))
- 捲動 X、GitHub 和 linux.do 這類一直在變的長網頁更順暢了，因為 Zigzag 在這段時間自己做的事更少了：Cookie 彈出視窗的檢查會等你停止捲動，捲過每則貼文都會改網址的論壇不再每次重畫側邊欄的網址，網頁的語言判斷也移到不會卡住視窗繪製的地方。「說明 › 回報問題」也會列出 Zigzag 停頓超過二十分之一秒的時刻，以及當時在做什麼。網頁在你捲動時也少做 Zigzag 的工作：只在可能開始滑動前往上一頁或下一頁時才監聽滑動，只在網頁載入後或你操作之後才尋找新的登入欄位。
- 對 120 Hz 來說太重的網站，重新開啟 Zigzag 後第一個網頁就以 60 開始，不會再卡頓到 Zigzag 重新發現為止；網站會記住一個月，清除瀏覽記錄或網站資料時一併忘記。被限制在 60 附近的網頁會等你停止捲動再切換更新率，不會在捲動途中切換。開啟低耗電模式或 Mac 發熱時，網頁從 60 附近開始。([#519](https://github.com/ZigaoWang/zigzag/issues/519))
- 你在「設定 › 開發者」中改過的功能旗標，開關旁邊會有「重設」按鈕，取代原本只顯示的「已更改」；Zigzag 預設值與 WebKit 不同的旗標（例如 Prefer Page Rendering Updates near 60fps）會在名稱下方註明。
- 滑動前往上一頁或下一頁放開時，網頁不會再先彈回原位才離開，而是順著滑動方向再移動一點並稍微變暗，接著下一個網頁直接出現在原處，不用看箭頭也知道滑動已生效。沒滑到底時網頁仍會彈回；開啟「減少動態效果」時網頁不會移動。([#508](https://github.com/ZigaoWang/zigzag/issues/508))
- 你在「設定 › 密碼 › 密碼管理器」中選取的密碼管理器延伸功能，即使 Zigzag 不認得它的名稱（例如 Litewarden），現在也會生效：Zigzag 不再提示儲存和填寫密碼，登入欄位中不顯示鑰匙圖示，通行密鑰也交給它處理。會關閉瀏覽器內建密碼儲存功能的延伸功能（例如在 Chrome 中的 Bitwarden 和 1Password）也會列在那裡並同樣生效，直到它把設定改回來，或你停用或移除它。([#513](https://github.com/ZigaoWang/zigzag/issues/513))
- 你允許使用位置的網站現在能取得你的位置。以前 macOS 從不詢問 Zigzag 能否使用你的位置，「系統設定 › 隱私權與安全性 › 定位服務」中也沒有 Zigzag，所以你允許的網站（例如 Google 地圖）始終找不到你的位置。現在你第一次允許網站時，macOS 會詢問一次。如果整台 Mac 的定位服務已關閉，或你拒絕了 Zigzag，網站會立刻收到拒絕，而不會一直等待。
- 按住 ⇧ 點按由網站自行開啟的連結（例如 YouTube 和部分 Google 頁面）時，也會和其他按住 ⇧ 點按的連結一樣在 Zigzag Mini 裡開啟，不再變成彈出的分頁。感謝 [Lakeland97](https://github.com/Lakeland97)。([#522](https://github.com/ZigaoWang/zigzag/pull/522))
- 像 Property Mate 這樣在背景開啟一個縮到最小的視窗來載入網頁的延伸功能，不會再把視窗帶到最前面。和 Chrome 一樣，視窗會直接進入 Dock；不要求聚焦的視窗會在你的視窗後面開啟，你的視窗仍在前面。感謝 [Lakeland97](https://github.com/Lakeland97)。([#521](https://github.com/ZigaoWang/zigzag/issues/521))
- 把登入狀態存在分頁工作階段儲存空間（sessionStorage）中的網站，例如 Microsoft 365，在 Zigzag 結束後重新開啟上次的工作階段，或為了更新而重新啟動後，你仍會保持登入。休眠中的分頁，或結束時開著的分頁，會在網頁載入前拿回它的工作階段儲存空間，和 Chrome 一樣。它儲存在你的個人資料資料夾中，只有你能讀取，私密視窗從不儲存；清除這個網站的資料或關閉分頁時，它也會一起刪除。「啟動時」設為「開啟新視窗」時會直接捨棄。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 網站或延伸功能為了讓一般點按打開自己的檢視器而刻意拿掉的連結，例如 Old Twitter Layout 裡的引用推文，⌘-點按或中鍵點按照樣會在分頁中打開，現在由 Zigzag 裡統一的一條規則處理，任何網站或延伸功能都能使用：把位址放在 `data-zigzag-href` 裡即可（[docs/extensions.md](https://github.com/ZigaoWang/zigzag/blob/main/docs/extensions.md)）。一般點按照樣打開檢視器。感謝 [Lakeland97](https://github.com/Lakeland97) 的設計方案。([#517](https://github.com/ZigaoWang/zigzag/issues/517))
- 把下載交給 App、指令碼或服務的規則，現在可以依檔案本身的類型（例如 torrent 或 pdf）來比對，而不只看網址。下載站的網址往往看不出檔案名稱，所以 .torrent 檔案現在無論網址長什麼樣子都能交給下載器。([#524](https://github.com/ZigaoWang/zigzag/issues/524))
- 因為 Zigzag Mini 連結、已安裝的網站或背景的 AI App 單獨打開 Zigzag 時，不會再丟掉上次工作階段的登入狀態：之後打開瀏覽器視窗、工作階段恢復時，工作階段 Cookie 和 sessionStorage 也會一起恢復，Microsoft 365 這類網站會保持登入。([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 巢狀放在某個分頁下的最後一個分頁移出後，它的箭頭會跟著消失，不會再留在那裡點了沒反應；把分頁往右拖、巢狀放到正上方的分頁下面時，也會顯示那條標出層級的線。感謝 [bkonia](https://github.com/bkonia)。([#526](https://github.com/ZigaoWang/zigzag/issues/526))
- 用滑鼠或觸控式軌跡板按住上一頁或下一頁按鈕，滑到清單裡的網頁再放開，又會前往該網頁了，和用手指一樣。之前在側邊欄頂端那一列和網頁上方的工具列裡，這樣放開沒有反應。([#509](https://github.com/ZigaoWang/zigzag/issues/509))
- 固定到網址列的延伸功能（例如 1Password）會在按鈕中完整、置中地顯示圖示。之前按鈕繪製後才取得的圖示會稍微偏移、看起來模糊。「網站設定」中的圖釘標記也移到方塊角落，不再蓋住圖示。
- 1Password 的工具列圖示現在會配合 Zigzag 的工具列：在深色空間裡，即使 Mac 是淺色模式，也會顯示給深色工具列用的圖示，反過來也一樣。
- 在側邊欄裡按住「上一頁」或「下一頁」再往下滑，不會再把整個視窗拖走：清單會打開，滑到某個頁面上放開就能前往，用滑鼠和用手指一樣。
- 連結在網頁上的 Zigzag Mini 裡開啟時，按 ⌘T 會先讓開 Mini，再打開瀏覽器的新分頁列，不會在 Mini 後面操作；側邊欄裡選取的列、輸入欄位和指令列也會保留自己的 Esc，不會被 Mini 搶走。感謝 [Lakeland97](https://github.com/Lakeland97)。([#528](https://github.com/ZigaoWang/zigzag/pull/528))

## [0.9.4] - 2026-11-24

閱讀器換了新設計，外觀與 Zigzag 的介面更一致。現在可以像 Arc 一樣擷取區域、網頁元素或整個網頁，也能透過「接力」在 iPhone、iPad 或另一台 Mac 上繼續瀏覽。按 ⌘Z 可復原分割顯示的調整，側邊欄寬度會記住，網頁縮放可以按住按鈕連續調整，也能直接輸入百分比。按住 Shift 點一下連結會在 Zigzag Mini 中開啟，取代原本的速覽。這版也加入了全新啟動選項、玻璃風格的空間配色、一律翻譯或一律不翻譯的選項、更簡潔的設定文字、觸控式螢幕支援，以及你的 Zigzag 卡片。

### 新功能
- 在「網站設定」的縮放一行裡按住 − 或 + 不放，縮放會繼續變化；按住 ⇧ 點一下百分比可以直接輸入，例如 130%，不用一檔一檔點過去。直接點一下仍然是回到實際大小。([#395](https://github.com/ZigaoWang/zigzag/issues/395))
- 閱讀器現在跟 Zigzag 其他地方一個樣子了。「寬」會鋪滿整個視窗（留著頁邊距），不再卡在一欄窄窄的寬度；「中」還是書本的行長，「窄」稍微再窄一點。視窗夠寬時，大圖和程式碼區塊會伸到頁邊距裡，圖片改成居中，不再貼著文字左邊。標題沒那麼粗了，正文開頭不再重複一遍作者，文章頂部的網站圖示和正文左邊對齊，段落間距也統一了。開著閱讀器時，網址列裡的閱讀器按鈕是按下的樣子。文章右上角有個 Aa 按鈕，往下讀時會淡出，往上捲動或把指標移到頂部附近時又會出現；點它會在下面開啟 Zigzag 自己的面板，和「顯示」選單裡的「閱讀器文字和顏色」一樣，每項都有名字：「文字大小」和網頁縮放一樣用 − 100% + 調，點百分比恢復；還有「字型」「欄寬」，「顏色」是簡單的圓點，跟系統設定裡選強調色一樣，選中的那個外面有一圈強調色。「自動」一半淺一半深，只帶一絲空間的顏色，文字對比度不變。改設定時正在讀的那一行會留在原地；開啟閱讀器時文字會輕輕浮上來，開了「減少動態效果」就只淡入。([#455](https://github.com/ZigaoWang/zigzag/issues/455))
- Zigzag 和 Safari 一樣支援「接力」。你可在 iPhone、iPad 或另一台 Mac 上繼續瀏覽最前方視窗的網頁；切換分頁或造訪其他網頁時也會同步更新。私密瀏覽視窗、Zigzag Mini、網頁 App、Zigzag 內建網頁、錯誤頁面、本機檔案和 `localhost` 網頁都不會透過接力分享。將 Zigzag 設為預設瀏覽器後，從 Safari 或其他裝置接力過來的網頁會在最前方視窗的新分頁中開啟；如果已為網站指定空間，就會在該空間開啟。這項功能依照「系統設定 › 一般 › AirDrop 與接續互通」中的「接力」設定。([#456](https://github.com/ZigaoWang/zigzag/issues/456))
- ⌘Z 可以復原對分割顯示平鋪大小的調整：每拖完一次網頁之間的分隔線算一步，「重設分割版面配置」也算一步；⇧⌘Z 可以重做。切到別的分頁後也能復原。感謝 [Lakeland97](https://github.com/Lakeland97)。([#435](https://github.com/ZigaoWang/zigzag/issues/435))
- 網址列在網頁上方時，星標放在網址欄位的末端，可以直接在那裡固定網頁。和側邊欄的網址列一樣，沒有東西可固定的地方不顯示星標：Zigzag 自己的網頁、新分頁和私密瀏覽視窗。感謝 [Lakeland97](https://github.com/Lakeland97)。([#437](https://github.com/ZigaoWang/zigzag/issues/437))
- 截圖和 Arc 一樣好用了。「檔案 › 截圖…」（⇧⌘2）、網站設定裡的「截圖」或指令列都能進入截圖：網頁會變暗，指標停在哪塊就醒目標示哪塊，點一下就截，超出視窗的部分也能截全；也可以拖一下選一塊區域，拖角和邊可以調大小、拖中間可以挪位置，按 Return 或「截圖」就截下來。「整個網頁」和以前的 ⇧⌘2 一樣截整頁，「可見區域」擷取螢幕上看到的。按 Esc 或「取消」結束。截好的圖會馬上複製，網頁角上彈出一張小卡片，可以儲存、分享，也能把縮圖直接拖到別的 App；儲存會放進下載資料夾，用網頁標題和時間命名。圖片跟螢幕一樣清晰，縮放和分割顯示都沒問題，除了你存的地方和剪貼簿，哪裡都不留，私密瀏覽視窗也一樣。([#457](https://github.com/ZigaoWang/zigzag/issues/457))
- 側邊欄滑出到網頁之上時，也可以拖移它的邊緣調整寬度，和在視窗裡佔位置時一樣；拖出來的寬度會成為之後每個新視窗的寬度，重新啟動後也一樣；連按兩下邊緣會恢復原來的寬度。([#431](https://github.com/ZigaoWang/zigzag/issues/431))
- 你的 Zigzag 卡片在「Zigzag › 關於 Zigzag」裡：上面有你的名字和開始用 Zigzag 的日期。卡片下面可以選卡面：空間顏色、雷射、石墨或紙白，選中的外面有一圈強調色，選好的會記住。卡片會跟著指標轉動，光澤也跟著走，點一下可以翻到背面。「儲存為圖片…」存出清晰的圖片，帶柔和的陰影，背景透明；「分享…」開啟 Mac 的分享選單。卡片就在你的 Mac 上產生，除非你分享，什麼都不會發出去。
- 閱讀器多了「空間」顏色：文章用你所在空間的顏色，和側邊欄同一個顏色，空間是淺色就淺、深色就深，文字和連結的對比度保證讀起來輕鬆。切換空間或改空間顏色時會馬上跟著變。([#455](https://github.com/ZigaoWang/zigzag/issues/455))
- 速覽現在就是 Zigzag Mini：按住 Shift 鍵點一下連結（或選「在 Zigzag Mini 中開啟連結」），它會在你的視窗上方的 Mini 裡開啟，和從其他 App 開啟的連結一樣；⌘O 把它移到一個分頁裡，就放在你點一下的那個分頁旁邊，Esc 關閉它。它在這個網頁自己的空間和個人資料裡開啟。從私密瀏覽視窗開啟時也是無痕的：頂部顯示「私密瀏覽」，不會記進瀏覽記錄。連結右鍵選單裡的「在速覽中開啟連結」改成了「在 Zigzag Mini 中開啟連結」，入門指南中按住 Shift 鍵點一下的那一步也改成了 Zigzag Mini。
- 「啟動時」可以選取「全新開始」：預設是「接著上次繼續」，選「全新開始」會開啟一個新視窗，把上次的工作階段（包括上一頁和下一頁的記錄）留給「瀏覽記錄 › 重新開啟上次工作階段」，並且在真正開啟網頁之前不會儲存新工作階段。感謝 [Lakeland97](https://github.com/Lakeland97)。([#433](https://github.com/ZigaoWang/zigzag/issues/433))
- 翻譯用起來和 Chrome、Safari 一樣了。網頁是別的語言時彈出的提示裡多了一個 … 選單，可以選「一律翻譯（這種語言）」「一律不翻譯（這種語言）」和「一律不翻譯此網站」。別的語言的網頁上，網址列裡有個翻譯按鈕，點開是同樣的選項，外加「翻譯」或「顯示原文」；網頁翻譯後按鈕保持按下的樣子。「設定 › 翻譯」裡列出一律翻譯、一律不翻譯的語言和一律不翻譯的網站，每項都能移除；還沒有一律翻譯的語言時，會提示你用網址列裡的翻譯按鈕來選。私密瀏覽視窗不會把網站存進清單：在那裡選「一律不翻譯此網站」只到視窗關掉為止。
- 新增的空間預設是石板灰：清亮的淺色透明玻璃，桌面會透過側邊欄顯出來，Mac 是淺色時幾乎是白色、略偏冷，深色時是深石板色。空間編輯器有十七種玻璃顏色，另外還有純白：中性的石板灰、岩灰、煙灰；接近白色、只帶一點淡淡顏色的霧藍、露綠、貝殼、蘭紫；冷色的蔚藍、藏青、海沫、松綠、蕨綠；暖色的檸檬黃、珊瑚、紅色；還有鳶尾紫和粉色。除了煙灰和藏青，都是淺色的透明玻璃，桌面看得很清楚，不會像蒙了一層灰；煙灰和藏青會讓視窗保持深色、文字是淺色，檸檬黃和珊瑚則保持淺色。有幾種帶自己的質感：岩灰是細細的亞麻紋理，煙灰和珊瑚帶一點顆粒感。鳶尾紫、珊瑚和藏青往下會稍微變深。你現有的空間顏色都不變。之前 0.9.4 測試版裡用這些顏色的空間會換成更清透的新版本；更早測試版的其他顏色，用「使用預設顏色」會換成最接近的新顏色。
- 有些網站會把 Zigzag 拒之門外，現在可以讓它以為你在用別的瀏覽器。「網站設定」裡的「使用者代理」可以選預設、Safari、Chrome、Firefox，或者選「自訂…」自己填，網頁會用它重新載入。設定對網站的子網域、Zigzag Mini、安裝的網頁 App 和彈出式視窗都有效；「設定 › 隱私 › 網站」會列出它，點 × 就能去掉。([#392](https://github.com/ZigaoWang/zigzag/issues/392))
- 側邊欄裡分頁的右鍵選單一直有「將分頁靜音」，固定分頁和收藏開啟時也有，所以可以在分頁出聲之前就先靜音。之後在這個分頁裡開啟別的網頁、重新載入或者它進入睡眠，都會保持靜音。感謝 [bkonia](https://github.com/bkonia)。([#490](https://github.com/ZigaoWang/zigzag/issues/490))
- 設定 › 一般中新增「自動安裝更新」，預設開啟，關閉後可以一直用現在的版本。Zigzag 仍會檢查更新，新版本會顯示在更新卡片上：點「更新」會下載並重新啟動到新版本，點「跳過」則不再提示這個版本，直到有更新的版本。「檢查更新…」仍能找到跳過的版本。感謝 [Lakeland97](https://github.com/Lakeland97)。([#492](https://github.com/ZigaoWang/zigzag/issues/492))
- Zigzag 支援觸控式螢幕，也支援透過「並行」在 iPad 上用手指操作。按住分頁、資料夾、空間或側邊欄空白處，會開啟它的選單。點會開啟新視窗的連結，跟用滑鼠點一樣；點面板或選單外面會把它關掉。點一下側邊欄的一行，會顯示平時只有指標移上去才出現的 × 和其他按鈕；調整側邊欄和分割顯示寬度的細條，以及每行的 ×，手指點在旁邊一點也能按到。滑鼠和觸控板的用法完全不變。
- 更多操作可以用手指完成了。按住分頁、資料夾、收藏或空間，不鬆手滑到選單上，在某一項上鬆手就選中它，在別處鬆手選單會留著，可以再點。如果不往選單上滑，而是往別處移，分頁就會被拿起來，可以調整順序、放進資料夾、拖到另一個分頁或網頁上分割顯示，或者拖到另一個空間。單指在側邊欄上左右滑可以切換空間，在網頁上雙指捏合可以顯示所有分頁（在某個分頁上張開手指就開啟它），在網頁上雙指左右滑可以後退或前進。滑鼠和觸控板的用法完全不變。
- 把分頁或固定網頁拖到網頁上時，預覽更清楚了：它會佔的那一半或四分之一用空間的強調色標出來，中間有張卡片寫著是哪個網頁、會在哪裡開啟，例如「在左側開啟」。卡片會避開指標和手指，標出的區域在各個位置之間平滑移動，拖回網頁外就淡出。按分割顯示網頁頂部的條拖移時也一樣。
- 在觸控式螢幕上可以用手指按住分割顯示網頁頂部的條拖移，把它挪到分割顯示裡的另一個位置，或拖回側邊欄，和用滑鼠一樣。
- 用手指在視窗頂部、側邊欄空白處或網頁上方的欄上連點兩下，會像按兩下一樣縮放視窗（或執行 Mac 設定的標題列按兩下操作）。在分頁清單的空白處連點兩下，會像按兩下一樣開啟新分頁。
- 在觸控式螢幕上，雙指在側邊欄上橫掃也能切換空間，和單指一樣。
- 在觸控式螢幕上，側邊欄隱藏時，單指從視窗邊緣往裡滑可以把它拉出來。拉出三分之一以上或快速一甩再鬆手，它就留著，直到你點一下網頁、選一個分頁，或者在網頁上把它滑回去；不然就會滑回去。全螢幕時也一樣。網頁上方欄裡的側邊欄按鈕，點在它旁邊一點也能按到。
- 隱藏的元素可以一個一個恢復了。在「網站設定」裡點「已隱藏 3 個」這一行，會列出這些元素，最新的在最上面，每個都有一個簡短的名字，下面用程式碼字體顯示它的選取器，點 × 就會馬上在網頁上重新顯示它；「全部還原」在清單最後。名字取自隱藏時元素自己的說明，例如它的標籤「Cookie notice」或標題「訂閱我們的電子報」；之前隱藏的元素或什麼都沒寫的元素，就用選取器命名，例如 div.cookie-banner。「設定 › 隱私 › 網站」的「已隱藏的元素」下面也會列出同樣的元素，先顯示最新的五個，同樣可以點 × 恢復。私密瀏覽視窗裡的清單只屬於那個視窗。感謝 [Lakeland97](https://github.com/Lakeland97)。([#498](https://github.com/ZigaoWang/zigzag/issues/498))
- 在觸控式螢幕上，側邊欄隱藏時，點一下視窗左上角紅黃綠按鈕的位置，就會同時顯示這些按鈕和側邊欄切換按鈕，幾秒後淡出。點一下切換按鈕會顯示側邊欄；從按鈕拖移時，側邊欄會跟著手指。在分割顯示中，這個按鈕會出現在最上方網頁的工具列上，位於上一頁按鈕前面。其餘時間網頁上不會有東西擋住，滑鼠和觸控板的用法不變。
- 在觸控式螢幕上，點一下已開啟的收藏會顯示它的 ×，點一下「分頁」標籤會顯示「清除」，就像用指標停留一樣。

### 修正
- 純色空間裡把側邊欄設為停留時顯示，120 Hz 螢幕上不再一頓一頓的了。停留時滑出的側邊欄是一塊玻璃卡片，在純色空間裡它用的是液態玻璃；側邊欄收起時這塊玻璃仍留在視窗裡，而視窗裡只要有液態玻璃，整個視窗在 ProMotion 螢幕上就只能每秒上屏 80 次，所以藏起側邊欄時網頁一頓一頓的，固定顯示側邊欄時反而流暢。現在純色空間裡的側邊欄改用霧面玻璃滑出，和霧面空間裡一樣，看起來相同，而且保持螢幕的完整重新整理率。透明空間裡仍是液態玻璃。([#394](https://github.com/ZigaoWang/zigzag/issues/394))
- 分割顯示收藏的 × 不會再蓋住網頁的圖示了。它在方塊的角上，點它會卸載所有網頁。
- 在 Zigzag Mini 裡點「在…中開啟」（⌘O）後，Zigzag 會帶著這個網頁來到最前面；目前桌面上有瀏覽器視窗時就放進那個視窗。以前視窗可能留在其他 App 後面或另一個桌面上。
- 滑鼠指向側邊欄裡分割顯示的那一行時，不會再冒出 Mac 自帶的灰色提示框顯示網頁標題了。改成顯示 Zigzag 自己的停留卡片。
- 設定裡說得更少：只是在重複標題的說明文字都去掉了，留下的說明都在講後果或提醒；以前用不同說法問同一個問題的選項，現在只用一種說法。延伸功能的網站存取權限裡，「在你點一下它時」改成「點一下時」。([#448](https://github.com/ZigaoWang/zigzag/issues/448))
- 網址列在沒有東西可固定的地方不再顯示星標：Zigzag 自己的網頁（設定、瀏覽記錄、封存）、新分頁和私密瀏覽視窗。以前它會灰著留在那裡，現在旁邊固定的延伸功能會佔用它的位置。感謝 [Lakeland97](https://github.com/Lakeland97)。([#442](https://github.com/ZigaoWang/zigzag/issues/442))
- 來自 Chrome 線上應用程式商店或 Firefox 附加元件的主題，以及用「從資料夾安裝」選的主題資料夾，不會再被安裝。Zigzag 不使用瀏覽器主題，所以會直接說明，並提示可以改空間的顏色；以前會把主題當成延伸功能裝上，裝好後什麼也不做。在應用店的主題網頁上點提示欄的「新增」，也只顯示這一行說明，不再出現「重試」按鈕，因為重試也只會得到同樣的結果。感謝 [Lakeland97](https://github.com/Lakeland97)。([#454](https://github.com/ZigaoWang/zigzag/issues/454))
- 翻譯很長的網頁不會再在 45 秒後放棄了。螢幕上看得到的部分先翻，翻好一段就換上一段，提示裡會顯示翻到多少了；只有連續 45 秒什麼都沒翻出來才會報錯。感謝 [orisred](https://github.com/orisred)。([#465](https://github.com/ZigaoWang/zigzag/issues/465))
- 紅黃綠按鈕和旁邊的按鈕現在正好在視窗頂部和網址列中間，上下留白一樣，不再偏下。
- 為了修好 macOS 26 上 Mac 的密碼清單，Zigzag 會在你的 Mac 上記一份很小的步驟日誌，絕不記你的登入資訊，放在 ~/Library/Logs/Zigzag/passwords.log。「輔助說明 › 報告問題」會附上它。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 輕掃後退或前進時，箭頭不會再掃到一半就變成實心，手指一停又變回空心。現在只有掃得夠遠箭頭才會變實心，手指停住不動時箭頭保持原樣。手指還在移動時快速一掃鬆手，照樣會後退或前進。感謝 [frarees](https://github.com/frarees)。([#377](https://github.com/ZigaoWang/zigzag/issues/377))
- 空間編輯器裡的色塊，滑鼠移上去不再放大，只顯示一圈淡淡的邊，和閱讀器裡一樣。([#455](https://github.com/ZigaoWang/zigzag/issues/455))
- 在「顯示所有分頁」裡，卡片滾到搜尋框下面時會出現一條細線，不會再像被硬切掉一樣。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 「新功能」裡，下面還有內容時按鈕上方會出現一條細線，往下滾後標題下面也會有，說明文字不會再被硬切掉。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 搜尋列的關閉按鈕和其他所有 ✕ 按鈕現在跟旁邊的按鈕對齊了，不會再低半個點。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 下載更新時，側邊欄裡那張卡片左右兩邊的邊距現在一樣了。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 歡迎視窗裡只需要選「是/否」的那幾步現在放在視窗中間了，底部按鈕上方不會再空一大塊。([#458](https://github.com/ZigaoWang/zigzag/issues/458))
- 在 GitHub（已登入）這類較重的網頁上，120 Hz 螢幕的捲動流暢了。從 0.9.3 beta 4 起，網頁被設成每秒最多畫 120 次；較重的網頁來不及每 8 毫秒畫完一次，捲動就在每秒 60 步和 120 步之間來回跳，看起來一頓一頓的，輕的網頁則跟得上。現在網頁按 WebKit 和 Safari 的方式繪製，穩定在每秒 60 次，捲動本身照樣按螢幕的完整重新整理率移動，在同一個網頁上實測流暢。想換回完整的繪製速率，可以在「設定 › 開發者 › 功能旗標」裡關掉 Prefer Page Rendering Updates near 60fps。感謝 [FammasMaz](https://github.com/FammasMaz)。([#394](https://github.com/ZigaoWang/zigzag/issues/394))
- 全螢幕時，關閉、最小化和全螢幕按鈕跟著選單列一起出現，下面有工具列或側邊欄時不再有自己的灰色條，只有網頁在下面時才有背景。感謝 [Lakeland97](https://github.com/Lakeland97)。([#469](https://github.com/ZigaoWang/zigzag/issues/469))
- Zigzag Mini 裡也能翻譯網頁了，在「顯示」選單或網頁的右鍵選單裡選，提示會顯示在 Mini 上。
- OldTwitter 在 x.com 上的圖示和字型能正常顯示了：延伸功能自己的檔案現在按 Zigzag 的地址讀取，網站的安全策略允許這個地址，所以它的圖示字型、載入圖片、清單圖示和分頁圖示不再顯示成空白方塊。引用推文裡的影片會就地播放，點它的控制按鈕會播放或暫停影片；點一下引用推文的其他地方只會開啟它自己的內容。感謝 [datarip](https://github.com/datarip)。
- 擷取區域時只點一下不拖移，Zigzag 不會再意外結束了。
- ⇧⌘C 在所有網站上都會複製網頁連結，和 Arc 一樣。以前在 GitHub 的檔案網頁上，因為 GitHub 也用這組鍵盤快速鍵複製檔案原文，按下去複製的是檔案內容。
- 開著「結束前詢問」時，只有按結束的鍵盤快速鍵才會詢問，和 Chrome 一樣：⌘Q，或者你在「設定 › 鍵盤快速鍵」裡給「結束 Zigzag」設的按鍵。從選單裡選「結束 Zigzag」或在 Dock 裡選「結束」會直接結束。還有檔案在下載時結束仍然會詢問。感謝 [Lakeland97](https://github.com/Lakeland97)。([#441](https://github.com/ZigaoWang/zigzag/issues/441))
- Zigzag 自己的網頁，例如設定、瀏覽記錄和封存，不能再拖進「已固定」、拖到固定的資料夾或網頁上，或者拖進收藏，和 ⌘D、星標一樣。分頁會留在原處。分頁的選單和指令列裡也不再為它們提供「固定分頁」和「新增到收藏」。感謝 [Lakeland97](https://github.com/Lakeland97)。([#472](https://github.com/ZigaoWang/zigzag/issues/472))
- 收藏很多時，空間名稱不會再被擠到側邊欄底部壓住底欄，分頁也不會看不見了。收藏最多佔側邊欄一半的高度，再多就在原地捲動；拖著分頁或收藏靠近收藏區的上下邊緣時也會自動捲動。
- 更多地方的同類按鈕長得一樣了。圖示選取裡的「選取影像…」和「使用網站圖示」換成了其他面板用的柔和膠囊按鈕，文字和搜尋框對齊。「設定 › 下載」裡規則和檔案類型的垃圾桶，滑鼠指到那一行才出現，和延伸功能、個人資料一樣。填寫密碼的選單，目前行的醒目標示和 Zigzag 其他選單一樣。
- 三頁和四頁的分割顯示也能固定了，而且會完整回來：開啟固定項、重啟之後、取消固定和按 ⌘Z 時，每一頁都在原來的位置。固定的分割顯示那一行和分頁清單裡的樣子、用法都一樣：每一頁都有自己的 ×，和分頁的分割顯示一樣，點它只卸載那一頁。三頁或四頁的固定分割顯示可以用「從分割顯示中移除」拿出其中一頁，選單裡不管幾頁都寫「固定分割顯示」和「取消固定分割顯示」。
- 固定的分割顯示現在也能靠拖移加網頁、拆出網頁，和分頁的分割顯示一樣。把分頁或固定的網頁拖到它那一行的左半邊或右半邊，就會成為第三頁或第四頁，停在上面時會亮出它要佔的那一半；已經四頁時只會移動這一行。按住某一頁上方的網址列拖出來：放在固定的網頁之間，它單獨留在「已固定」裡；放到分頁之間，它就變成分頁。剩下的網頁還是一個固定的分割顯示，只剩一頁時就是單獨的固定網頁。每一步都能用 ⌘Z 復原。
- Zigzag 更多地方看起來、用起來都一樣了。指令列裡選中的結果和設定裡一樣是一層淺淺的底色。空間規則的比對方式說明在 Zigzag 自己的面板裡開啟，按 Esc 或點外面就會關上。「顯示所有分頁」的搜尋框打字時會顯示強調色的邊框，和其他搜尋框一樣。搜尋沒有結果時只說一句，例如「沒有與『x』符合的分頁。」，在設定、顯示所有分頁、圖示選取、密碼、瀏覽記錄和封存裡位置都一樣。新手引導、歡迎頁、匯入、密碼選單和顯示所有分頁用的按鈕和 App 其他地方一樣，密碼選單的醒目標示也會像其他選單一樣在行之間滑動。
- 開著「結束前詢問」時，在沒有拉丁字母的鍵盤版面配置（例如俄語或希臘語）下按 ⌘Q 也會詢問了，以前會直接結束。([#441](https://github.com/ZigaoWang/zigzag/issues/441))
- 有網站存取權限的延伸功能，帶著自己的請求標頭、不帶 Cookie 去存取這個網站時能連上了，例如 Litewarden 這類連自建 Vaultwarden 的密碼管理器。這種請求現在由 Zigzag 替它發出，不帶你的 Cookie；以前伺服器不返回 CORS 頭就會失敗。感謝 [Kronight](https://github.com/Kronight)。([#478](https://github.com/ZigaoWang/zigzag/issues/478))
- 全螢幕時拖移側邊欄、網頁上方的欄或分割顯示網頁頂上那條的空白處，視窗不會再跟著移動了；不是全螢幕時還是可以拖移視窗。感謝 [liverHawk](https://github.com/liverHawk)。([#483](https://github.com/ZigaoWang/zigzag/issues/483))
- 裝了 uBlacklist 這類在很多網站上執行大腳本的延伸功能時，啟動 Zigzag 不會再佔滿幾 GB 記憶體和交換空間了。WebKit 以前會為腳本執行的每個網站各存一份，每個網頁程序和延伸功能程序裡都有，uBlacklist 1 MB 的腳本加上 193 個 Google 網站，最多用到 17 GB。現在 Zigzag 像 Safari 一樣讓 WebKit 每個腳本只存一份。感謝 [Kronight](https://github.com/Kronight)。([#485](https://github.com/ZigaoWang/zigzag/issues/485))
- 在 macOS 26 上，從 Mac 的「密碼」清單裡選一個登入資訊，應該會把使用者名稱和密碼都填好。macOS 26 只會填 Zigzag 蓋在網頁上的那個隱藏密碼欄，從不填旁邊的使用者名稱欄，所以現在兩個欄位用同一種類型，並且會稍等一下，接住密碼之後才到的使用者名稱。如果只拿回了密碼，游標會停在空著的使用者名稱欄裡，直接輸入就行。感謝 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 網頁上重複出現的文字（例如頁首和頁尾裡重複的選單）只翻譯一次；已翻譯過的文字在結束 Zigzag 前會直接顯示，同一網站的下一個網頁翻得更快。感謝 [orisred](https://github.com/orisred)。([#465](https://github.com/ZigaoWang/zigzag/issues/465))
- 每個其他語言的網頁都會提示翻譯，而不只是網站的第一個網頁。用 × 關掉提示後，這個視窗開著期間該網站不再提示。
- 已翻譯的網頁重新載入後，「翻譯」會重新翻譯，而不是當作「顯示原文」。
- 網頁翻譯期間，網址列的翻譯按鈕會顯示為強調色。
- 從「保持在最前面」的視窗開啟的彈出式視窗會出現在它上面，並同樣保持在最前面，不會被擋在後面。從全螢幕 App 上方的 Zigzag Mini 開啟時，也會出現在那個 App 上面。
- 在網頁裡點一下或按鍵後，網頁緊接著開啟的彈出式視窗會直接開啟，不再詢問去哪裡開啟，Zigzag Mini 裡也一樣。跳轉到的新網頁不會沿用你在上一個網頁裡的點一下。
- 管理工作階段或分頁的延伸功能能看到你關掉的分頁和視窗了。有 sessions 權限的延伸功能會拿到「瀏覽記錄 › 最近關閉」裡能恢復的那些，最新的在前，也能用同樣的方式重新開啟；私密瀏覽視窗裡的從不出現。([#486](https://github.com/ZigaoWang/zigzag/issues/486))
- 資料夾或空間裡的固定網頁一下子換了順序（而不只是挪了一個）時，以及從別的瀏覽器匯入書籤開始和結束時，延伸功能都會收到通知，可以等匯入完再處理，不用每加一個書籤就反應一次。([#487](https://github.com/ZigaoWang/zigzag/issues/487))
- 延伸功能給還沒執行內容腳本的分頁發訊息時，現在會和 Chrome 一樣收到「Could not establish connection. Receiving end does not exist.」錯誤，延伸功能就能注入腳本後重試，而不是收不到回應一直等著。內容腳本或延伸功能網頁發出的訊息如果延伸功能裡沒有任何地方在監聽，也會這樣報錯。有監聽器收到但沒有回覆的訊息仍然返回空結果，不報錯。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- `chrome-extension://` 地址現在和 Chrome 一樣會開啟對應延伸功能的網頁：在網址列裡輸入、由延伸功能自己開啟，或從延伸功能自己的網頁裡點過去都可以，例如 Hotspot Shield 的歡迎頁和設定頁。沒有安裝的延伸功能的地址會馬上說明，不再先停在空白分頁上；網站上指向這種地址的連結仍然打不開。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 要設定代理的 Firefox 延伸功能（.xpi），例如為 Firefox 做的 VPN，現在會在安裝確認和「設定 › 延伸功能」裡說明：用 Firefox 的代理 API 設定代理在 Zigzag 裡無法使用。Zigzag 沒有可以執行這個 API 的地方，所以這類延伸功能在這裡沒法讓網頁走它的伺服器。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 延伸功能發出的請求如果正文是位元組、自己沒有標明類型，由 Zigzag 代發（為了帶上網站的 Cookie 或繞過 CORS）時，不會再被標成表單資料了。它現在和 Chrome 一樣帶著延伸功能請求本來的類型，讀取類型的伺服器不會再把原始位元組（例如 protobuf 格式的登入請求）當成表單。([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 延伸功能在你使用時請求存取某個網站（例如 uBlacklist 新增訂閱、啟用規則集訂閱連結時），Zigzag 會像 Chrome 一樣先彈出確認。允許後延伸功能就能存取這個網站，重新啟動後也一樣；不允許就告訴它被拒絕。以前不問就直接拒絕，所以它的按鈕點了沒反應。感謝 [Kronight](https://github.com/Kronight)。([#489](https://github.com/ZigaoWang/zigzag/issues/489))
- 從 Arc 匯入時，你固定的分割顯示還是分割顯示，不管在「已固定」頂層還是資料夾裡，不再拆成一個個單獨的網頁。巢狀超過八層的資料夾裡的網頁會放進第八層，不會再丟掉。再匯入一次，之前匯入進來、還挨在同一個資料夾裡的網頁會重新組成分割顯示；你挪過的網頁不會動。感謝 [evannotfound](https://github.com/evannotfound)。([#391](https://github.com/ZigaoWang/zigzag/issues/391))
- Mac 切換到深色，或者網站的深色網頁設定改了的時候，正在載入的網頁現在會用新的樣子開啟。以前開啟新網站的網頁收不到這個變化，會一直是淺色，要重新整理或點個連結才變過來。
- 在別的網站裡嵌入的影片上點「在 YouTube 上觀看」，現在會和點 YouTube 連結一樣，在你給 YouTube 選的空間中開啟，不再留在目前空間。其他嵌入內容裡會新開分頁的連結也一樣，網頁自己的彈出式視窗仍然留在原處。感謝 [retorquere](https://github.com/retorquere)。([#286](https://github.com/ZigaoWang/zigzag/issues/286))
- 回到某個空間時，YouTube 影片不會再直接帶聲音播放了。分頁自己重新載入時，例如它進入了睡眠、網頁停止了，或是 Zigzag 重新開啟後恢復的，現在有聲音的內容會等你點播放，和 Safari、Chrome 一樣。你自己開啟的網頁仍會自動播放，正在播放的分頁切走再切回來也會繼續播放。感謝 [retorquere](https://github.com/retorquere)。([#493](https://github.com/ZigaoWang/zigzag/issues/493))
- 點分割顯示標題列上的「交換」後，兩邊的網頁會馬上換位置。之前只有側邊欄那一行換了，螢幕上的網頁要等再點一下才換，這時點一邊可能會選中另一邊的網頁，⌘F 的搜尋列也會出現在一邊、卻在另一邊搜尋。
- 「設定 › 一般 › 啟動時」的選項改成和其他設定一樣的說法：「接著上次繼續」或「開啟一個新視窗」。感謝 [Lakeland97](https://github.com/Lakeland97)。([#494](https://github.com/ZigaoWang/zigzag/issues/494))
- 在安裝成 App 的網站（例如 Gmail）裡點開新分頁的連結，會在瀏覽器裡開啟，不會再替換掉 App，網站先經過自己的跳轉頁也一樣。指向 App 自己網頁的連結還是在 App 裡開啟。感謝 [retorquere](https://github.com/retorquere)。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 重新啟動後恢復的分頁和從睡眠中喚醒的分頁，現在顯示網站此刻的網頁。以前會顯示 Zigzag 上次載入時的樣子，不管隔了多久，所以網站的主題或登入狀態變過之後（例如 GitHub 設成了深色主題），要重新載入才對。
- 把分頁剛拖過側邊欄到網頁上時，如果網頁正提示可以在那裡開啟，不會再跳到下一個空間。
- 開啟「設定 › 分頁 › 離開 Zigzag 時顯示小播放器」後，切到另一塊顯示器、而影片所在的視窗還顯示在原來的顯示器上時，影片會留在網頁裡；等這個視窗被擋住、最小化、隱藏或那塊顯示器換了桌面，才會移到小播放器。感謝 [Lakeland97](https://github.com/Lakeland97)。([#496](https://github.com/ZigaoWang/zigzag/issues/496))
- 切換空間或分頁時，如果新網頁網址列裡的按鈕更少，地址不會再閃一下被截斷的名字（例如「…eloper.apple.com」）。
- 用手指在分頁、空間的圓點或側邊欄邊緣上連點兩下，現在會像按兩下一樣：重新命名分頁、編輯空間、還原預設寬度。
- 設成「一律不翻譯」的語言或網站，網址列裡不會再顯示翻譯按鈕。想翻譯時仍可以用「顯示 › 翻譯網頁」。
- 網站自己開啟彈出式視窗時（例如「使用 Google 帳號登入」的視窗），Zigzag 詢問裡的填色按鈕現在點一下就按上面寫的位置開啟，按 Return 也一樣。以前點它只會展開清單，就算要的就是它顯示的那項，也得點兩次。其他位置在旁邊箭頭的選單裡，還是點一下就行。
- 「顯示 › 分開分頁」的鍵盤快速鍵改成 ⌃⌘\，不再與 1Password 的全域快速鍵 ⌥⌘\ 衝突。你在「設定 › 鍵盤快速鍵」中自訂的快速鍵不受影響。
- 側邊欄裡每個分頁、固定網頁和空間的選單都會顯示鍵盤快速鍵，不再只有目前那個才顯示。
- 統一了所有介面用詞：「選取」「自訂」「App」「網站設定」在每個地方都是同一種說法，入門指南也統一用「選取」來說明如何操作選單。
- 選單和按鈕統一名稱和鍵盤快速鍵：固定網頁和收藏會顯示「複製連結」「取消固定分頁」和「移至分頁」的快速鍵，選取的項目會在「關閉」旁顯示 ⌘W。「網站設定」和 Zigzag Mini 的提示會使用你在「設定 › 鍵盤快速鍵」中設定的按鍵；指令列和選單列同樣使用「設定…」，無法固定的網頁會停用選單列中的「固定分頁」。
- 不論從哪裡操作，網址列和選單都會同步。從選單、拖移或按 ⌘Z 固定或取消固定網頁，星號會跟著更新。在「設定」和「瀏覽記錄」中不會顯示星號，選單中的「固定分頁」和「將分頁固定到資料夾…」也無法使用。分割顯示的另一個網頁開著閱讀器時，閱讀器按鈕會維持按下的樣子。更改快速鍵後，按鈕提示會立即更新，Zigzag Mini 也一樣。在任一視窗選取「一律翻譯」或「一律不翻譯」，其他視窗的翻譯按鈕和「設定 › 翻譯」會同步更新。關閉「網站設定」後，「設定 › 隱私」會立刻列出你做的選取。即使分頁群組中有「設定」，仍可從選單將其他分頁加入收藏。
- 捲動 PDF 時，即使只露出一點點下一頁的邊緣，Zigzag 也不會再意外結束。感謝 [ldhieu](https://github.com/ldhieu)。([#507](https://github.com/ZigaoWang/zigzag/issues/507))
- 側邊欄的分割顯示選單現在和「顯示」選單、指令列一樣，都使用「分開分頁」。

## [0.9.3] - 2026-11-21

來自其他 App 的連結會在 Zigzag Mini 中開啟；網站可以有自己的圖示；空間編輯器更清爽；更新卡片會顯示進度；每個網站的設定都能單獨修改；已固定的資料夾可以全部在分頁中開啟；清除 Cookie 時可以保留你選的網站；同一網站的不同路徑可以歸到不同空間；可以手動讓網頁休眠；可以在設定裡檢查延伸功能更新；你允許的延伸功能可以在私密瀏覽視窗裡執行；支援 Firefox 延伸功能；延伸功能可以用網址列關鍵詞；分割顯示的網頁大小可以自由調整；可以在網址列直接固定網頁；側邊欄的右鍵選單都換成了 Zigzag 自己的選單；另外修復了分割顯示、像 Chrome 一樣關閉和重新開啟分頁、120 Hz 下的捲動、「密碼」清單、切換分頁的鍵盤快速鍵、延伸功能的網站存取權限、全螢幕、通行密鑰、Proton Pass、Passbolt、YouTube 上 ⌘ 選取、固定群組、GitHub 上的尋找等問題。

### 新功能
- 執行腳本的下載規則會在網頁上顯示進度：執行時顯示「正在執行腳本」，結束後顯示「腳本執行完成」或「腳本執行失敗」，並附上腳本最後輸出的一行，規則不會再悄悄執行。把連結交給 App、下載工具或預設瀏覽器的規則，成功後每次開啟 Zigzag 會提示一次。感謝 [Lakeland97](https://github.com/Lakeland97)。([#307](https://github.com/ZigaoWang/zigzag/pull/307))
- 網站可以有自己的圖示。在「網站設定」的 ⋯ 選單裡選「變更網站圖示…」，會開啟和分頁一樣的圖示選取，有符號、表情符號和「選取影像…」，這個網站的所有分頁、固定分頁、收藏和瀏覽記錄都會用它。分頁自己的圖示仍然優先，「使用網站圖示」可以換回網站原來的圖示。「設定 › 隱私 › 網站」會列出它，可以忘掉；在私密瀏覽視窗裡設定的只到視窗關閉為止。感謝 [bkonia](https://github.com/bkonia)。([#310](https://github.com/ZigaoWang/zigzag/issues/310))
- 「設定 › 隱私 › 網站」裡，給一個網站做的每個選取各佔一行，用的是和網站設定裡一樣的控制元件，每行都有一個 ×，只忘記那一項，不再是一句話加一個「忘記」。JavaScript 和延伸功能現在放在網站設定的「權限」頁，和相機等放在一起；給某個網站關掉延伸功能會按個人資料分別記住。感謝 [Lakeland97](https://github.com/Lakeland97)。([#311](https://github.com/ZigaoWang/zigzag/issues/311), [#312](https://github.com/ZigaoWang/zigzag/issues/312), [#313](https://github.com/ZigaoWang/zigzag/issues/313), [#314](https://github.com/ZigaoWang/zigzag/issues/314))
- 空間編輯器更簡單了。一排色塊裡有「使用預設顏色」（空間建立時的顏色）、六個預設、空間的背景影像和「自訂」，想要自己的顏色時點「自訂」，下面會展開色輪和「明暗」。「效果」在色塊下面，「個人資料」移到最下面，只佔一行，滑鼠停在上面會說明個人資料的作用。背景現在也是一個色塊：點一下它選取影像，點角上的 × 去掉影像。
- 「設定 › 延伸功能」裡每個延伸功能的下面都有「網站存取權限」：在所有網站上、在你點一下它時或在特定網站上，特定網站會列出來，可以新增和移除。它和網址列旁延伸功能選單裡的「網站存取權限」是同一個選項。感謝 [git-bhanu](https://github.com/git-bhanu)。([#324](https://github.com/ZigaoWang/zigzag/issues/324))
- Raindrop.io 等只在需要時才申請網站權限的延伸功能，在「網站存取權限」裡選「在所有網站上」後就能正常使用。之前這個選項實際上沒給它們任何網站的權限，它們存取自己伺服器的請求都會被攔下，Raindrop 看起來像壞了或沒登入。沒選之前，選單也不再顯示它已選中。感謝 [git-bhanu](https://github.com/git-bhanu)。([#324](https://github.com/ZigaoWang/zigzag/issues/324))
- AI 應用可以用 `snapshot` 像讀屏軟體那樣檢視網頁，並按引用操作找到的內容：每個連結、按鈕、欄位和選單都有一個像 `e12` 這樣的簡短引用，`click`、`type`、`scroll` 和 `press_key` 都可以用它，不必再去猜 CSS 選取器。引用只代表某個元素當時的樣子，所以網頁改動了它或重新載入後，應用會被告知重新檢視，而不會點到別的東西。快照只包含網頁上看得到的內容：網頁對你隱藏的文字不會出現，按鈕按它顯示的文字命名（只顯示一個符號時，例如 ×，則按它的標籤命名），指向其他網站的連結和混用不同字母的詞會被標出，網頁的文字都放在引號裡，不會被當成 Zigzag 自己的話。目標被別的東西擋住時（就像 Cookie 橫幅擋住你一樣），點一下會被拒絕；`type` 和 `press_key` 也不會再使用已停用或鍵盤無法進入的欄位。現在任何工具都不會給出銀行卡資訊、一次性驗證碼之類的內容，規則和 Zigzag 不為休眠的分頁儲存它們時一樣；由你儲存的資料填寫的內容，在應用自己輸入之前只會顯示為「已填寫」。([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- 右鍵點一下已固定的資料夾，選單裡有「全部在分頁中開啟」，會按順序開啟它和其中資料夾裡的所有已固定分頁，並顯示第一個。超過 10 個會先問你，⌘Z 可以再把它們關掉。裡面還有資料夾時，選單裡還有「全部展開」和「全部摺疊」，一次展開或摺疊整個資料夾樹。感謝 [mrfragger](https://github.com/mrfragger)。([#343](https://github.com/ZigaoWang/zigzag/issues/343))
- 可以為你選取的網站保留 Cookie。「清除 Cookie…」會讓你在其他所有網站上結束登入，這些網站則不受影響；開啟「設定 › 隱私」中的「結束 Zigzag 時清除 Cookie」後，每次結束都會清除其餘網站的 Cookie。在網站設定中開啟「保留 Cookie」，或在「設定 › 隱私」中新增網站；一個網站同時包括 http、https 和所有子網域。感謝 [mrfragger](https://github.com/mrfragger)。([#334](https://github.com/ZigaoWang/zigzag/issues/334))
- 用到 Hyper 鍵（⌃⌥⇧⌘ 一起按）的鍵盤快速鍵，在「設定 › 鍵盤快速鍵」、指令列和錄製鍵盤快速鍵時只顯示一個 ✦ 鍵帽，不再列出四個修飾鍵。在設定裡搜「hyper」也能找到。感謝 [JonasNowak](https://github.com/JonasNowak)。([#352](https://github.com/ZigaoWang/zigzag/pull/352))
- 可以直接在網頁上固定。網址列右端的星標會把目前網頁固定到所在空間「已固定」的末尾，網頁已固定時星標是實心的；再點一次會取消固定，和 ⌘D 一樣。連結的右鍵選單在「開啟連結」各項下面有「固定連結」，不用開啟就能固定連結，名稱取自連結文字。按住 ⇧ 點一下星標、「固定連結」或分頁的「固定分頁」，或按 ⇧⌘D（「檔案 › 將分頁固定到資料夾…」），可以選取「已固定」頂部、該空間裡的資料夾或新增一個，並給網頁命名。分頁群組和分割顯示會作為一個整體固定和移動：選取位置的面板會寫「固定群組」或「固定分割顯示」，群組放進資料夾時會作為自己的資料夾放進去，裡面的分頁都在。「已固定」提示改用星標，並有一個選單，可以把網頁移到資料夾、「已固定」頂部或收藏，或者取消固定；即使你切換了空間，它也會在網頁固定時所在的空間裡移動，每次移動都可以用 ⌘Z 復原。私密瀏覽視窗裡不會固定任何東西，所以那裡沒有「固定連結」。指令列裡的固定命令也改用星標。([#326](https://github.com/ZigaoWang/zigzag/issues/326))
- 同一網站的不同路徑可以在不同空間中開啟，例如 github.com/org1 在「工作」中開啟，github.com/org2 在「個人」中開啟。「設定 › 空間」裡的規則從上往下排，用第一條符合的規則。點一下規則即可編輯，右鍵點一下可啟用或停用，拖移可調整優先順序。如果一條規則覆蓋了另一條，兩條規則都會顯示提示。路徑不區分大小寫。地址可以帶埠輸入，如 localhost:3000，規則會用於這個網站的所有連接埠。原來設好的網站會變成規則，仍然在原來的空間中開啟。感謝 [pyoio](https://github.com/pyoio)。([#289](https://github.com/ZigaoWang/zigzag/issues/289))
- 「設定 › 外觀 › 側邊欄大小」新增「自訂」：選它以後，用 − 和 + 把側邊欄設成 80% 到 150%，點一下百分比會回到 100%。感謝 [Lakeland97](https://github.com/Lakeland97)。([#361](https://github.com/ZigaoWang/zigzag/issues/361))
- 網站要開啟 App 時，提示會說清楚是誰在請求（「app.slack.com 想要開啟 Slack App。」），「取消」和「開啟 Slack」放在右邊，「僅此一次」選單換成了「一律允許」核取方塊。其他網站請求也改用「記住對此網站的選取」核取方塊，視窗太窄時按鈕會豎著排，不會被截斷。
- 側邊欄的右鍵選單更短了，而且各處的順序都一樣。只屬於這一行的操作放在最前面：固定分頁離開了原來的網頁時，有「回到固定的網頁」和「將目前網頁設為固定網頁」；分割顯示裡有「結束分割顯示」，三四個網頁的分割顯示裡還有「從分割顯示中移除」，只移走這一個網頁。接下來是網頁本身、放在哪裡、在哪裡顯示、名稱和圖示，關閉放在最後。「移到」把新增視窗、Zigzag Mini 和你的空間放在同一個清單裡，「新增到群組」和「新增到資料夾」的第一項是新增，用不上的專案直接不顯示，不再變灰，目前的分頁會顯示鍵盤快速鍵。在分割顯示那一行的某一半上點一下右鍵，會顯示那個網頁的選單。「翻譯網頁」在「顯示 › 翻譯網頁」、「網站設定」和網頁自己的選單裡，不再放在分頁的選單中。感謝 [Lakeland97](https://github.com/Lakeland97)。([#327](https://github.com/ZigaoWang/zigzag/issues/327))
- 安裝為 App 的網站，工具列右端多了「網站設定」按鈕，和 Zigzag Mini 裡的一樣。點開是和瀏覽器視窗裡一樣的面板，針對這個 App 的網頁：權限、各項開關、縮放和深色網頁、延伸功能，還有帶「清除 Cookie 和資料」的 ⋯ 選單。改的是這個網站的設定，所以瀏覽器視窗裡這個網站的分頁也會跟著變。延伸功能的彈出式視窗仍然只能從瀏覽器視窗開啟，所以在這裡點一下延伸功能會顯示它的選單。感謝 [Lakeland97](https://github.com/Lakeland97)。([#356](https://github.com/ZigaoWang/zigzag/issues/356))
- 延伸功能可以在私密瀏覽視窗中執行了，前提是你允許。在「設定 › 延伸功能」裡，開啟某個延伸功能下面的「允許在私密瀏覽視窗中使用」；在你開啟之前，所有延伸功能預設都是關著的。允許之後，它在私密瀏覽視窗裡和在普通視窗裡一樣能用，也能看到私密瀏覽視窗的分頁和下載；其他延伸功能仍然看不到任何私密瀏覽的內容，私密瀏覽視窗也照樣不保留瀏覽記錄。([#353](https://github.com/ZigaoWang/zigzag/issues/353))
- 「摺疊所有資料夾」和「展開所有資料夾」可以一次摺疊或展開一個空間裡所有的固定資料夾。在固定分頁上方空間名稱的右鍵選單裡，以及「顯示」選單裡。感謝 [mrfragger](https://github.com/mrfragger)。([#343](https://github.com/ZigaoWang/zigzag/issues/343))
- 彈出式視窗在「保持置頂」旁邊多了「複製連結」和「在新分頁中開啟」。點「在新分頁中開啟」或按 ⌘O，網頁會在開啟它的視窗裡變成一個分頁，放在它登入時所用資料的空間裡，彈出式視窗隨之關閉；登入用的彈出式視窗不會自己變，除非你把它移過去。點一下地址會選中完整地址方便複製，右鍵點一下地址有「複製連結」。重新載入、尋找、縮放、前進後退、⇧⌘C 和網頁檢查器在彈出式視窗裡也能用了。
- 「設定 › 外觀」裡的「側邊欄放在右側」開關換成了「側邊欄位置」選單，可以選左側或右側，一眼就知道側邊欄在哪邊。「顯示 › 將側邊欄移到右側」和「將側邊欄移到左側」照舊。感謝 [Lakeland97](https://github.com/Lakeland97)。([#360](https://github.com/ZigaoWang/zigzag/issues/360))
- 「設定 › 通用」裡每個已安裝的 App 都多了一個「開啟」按鈕，就在「在『Finder’中顯示」前面。和點一下它的 Dock 圖示一樣，會開啟這個 App；視窗已經開著的話就把它帶到前面。感謝 [Lakeland97](https://github.com/Lakeland97)。([#355](https://github.com/ZigaoWang/zigzag/issues/355))
- 側邊欄的邊緣和分割顯示網頁之間的分隔線更容易抓住了：指標在分隔線兩側幾個點內就能拖移，並顯示調整大小的指標，側邊欄裡分頁行旁邊的空白處也算在內。覆蓋在網頁捲軸上的部分更少，拖移時分隔線從原來的位置開始移動，不會一下跳到指標那裡。感謝 [Lakeland97](https://github.com/Lakeland97)。([#362](https://github.com/ZigaoWang/zigzag/issues/362))
- 分頁的右鍵選單裡多了「讓網頁休眠」，「檔案」選單裡也有，作用於目前分頁。它會像 Zigzag 自動休眠那樣讓網頁休眠：網頁被釋放，瀏覽到的位置會保留，點一下分頁就會重新載入。選中多個分頁時顯示為「讓 3 個網頁休眠」。正在播放聲音、通話中、在小播放器裡播放或者有你輸入的文字的網頁不會休眠，會提示原因。分頁會顯示休眠時的虛線圈，停留卡片會寫明是你讓它休眠的。讓目前分頁休眠時，會切回你之前看的那個分頁；讓分割顯示裡的一個網頁休眠時，它會離開分割顯示，你留在另一個網頁上。感謝 [Lakeland97](https://github.com/Lakeland97)。([#342](https://github.com/ZigaoWang/zigzag/issues/342))
- 「設定 › 延伸功能」裡多了「檢查更新」按鈕。點一下就會馬上檢查所有來自 Chrome 線上應用程式商店的延伸功能，不用等每天一次的自動檢查，檢查完會告訴你結果：都是最新版本、更新了幾個，或者有幾個沒能檢查。要求更多權限的更新還是和以前一樣等你核准，只有一個這樣的更新時，會直接開啟它的檢視視窗。([#406](https://github.com/ZigaoWang/zigzag/issues/406))
- 「設定 › 分頁 › ⌃Tab 切換到」可以選 Control-Tab 的作用：「最近用過的分頁」，也就是和以前一樣按最近使用排列的切換器；或者「側邊欄裡的下一個分頁」，像 Chrome 一樣沿側邊欄往下走，⌃⇧Tab 往上。([#403](https://github.com/ZigaoWang/zigzag/issues/403))
- 可以從檔案安裝 Firefox 延伸功能了：在「設定 › 延伸功能 › 從檔案安裝…」裡選 **.xpi** 檔案，這個按鈕以前叫「從資料夾安裝…」，資料夾照樣能選。延伸功能用的是 WebKit 自帶的 `browser` API，和 Chrome 延伸功能一樣，另外補上了 Firefox 的 `runtime.getBrowserInfo`。容器這類 Firefox 獨有的 API 暫不支援。Firefox 延伸功能不會自動更新。感謝 [Lakeland97](https://github.com/Lakeland97)。([#277](https://github.com/ZigaoWang/zigzag/issues/277))
- 在 addons.mozilla.org 上點「新增到 Firefox」就能裝延伸功能：Zigzag 會先用商店公佈的 sha256 核對檔案，再彈出平常的安裝面板。以後用同樣的方式新增新版本，會替換已經裝好的那個。為了讓這個按鈕出現，開啟 addons.mozilla.org 時會以 Firefox 的身分請求網頁，不管你給它選了什麼使用者代理。其他網站的 .xpi 還是當普通檔案下載。感謝 [Lakeland97](https://github.com/Lakeland97)。([#414](https://github.com/ZigaoWang/zigzag/issues/414))
- 你允許的網站可以存取這台 Mac 上監聽連接埠的程式，例如編輯器、下載助手或配套 App 執行的本地代理。Chrome 和 Firefox 允許安全網頁存取 `http://localhost` 和 `ws://localhost`，WebKit 卻把它當作混合內容拒絕，所以改由 Zigzag 以網站自己的身分發出請求，再把結果交給它。預設關閉：先在「設定 › 隱私 › 允許網站存取這台 Mac 上的 App」裡開啟，再在網站設定裡開啟該網站的「這台 Mac 上的 App」。網頁無法自己申請這兩項。延伸功能存取這台 Mac 上的程式和以前一樣。開啟這項設定後，「設定 › 延伸功能」裡每個延伸功能還會多一個「這台 Mac 上的 App」開關，預設關閉，開啟後即使延伸功能沒有這個地址的存取權限，它的 `http://localhost` 請求也能透過。只限本機回送介面：不包括區域網路，不包括其他機器，不包括瀏覽器遮蔽的埠（例如郵件用的 25），也不包括圖片、腳本和樣式表。([#321](https://github.com/ZigaoWang/zigzag/issues/321))
- 在三四個網頁的分割顯示裡，拖移網頁之間分隔線交匯的地方，可以同時調整兩個方向的大小，指標在那裡會變成斜向的調整箭頭。在四個網頁的網格里，按住 ⇧ 拖移左右網頁之間的分隔線，只會移動指標這一側的那一段，這樣上面兩個網頁的寬度可以和下面的不一樣。分開之後每一段都能單獨拖移，在中間附近鬆開會吸附到中間，網頁頂欄裡的「重設分割版面配置」會讓網格重新均分。不按 ⇧ 拖移仍然和以前一樣移動整條線，連按兩下分隔線仍會讓它回到中間。感謝 [Lakeland97](https://github.com/Lakeland97)。([#316](https://github.com/ZigaoWang/zigzag/issues/316), [#309](https://github.com/ZigaoWang/zigzag/issues/309))
- 延伸功能的網址列關鍵詞可以用了，例如 Raindrop.io 的「rd」。在指令列裡輸入關鍵詞，再按空格或 Tab：輸入欄位前面會顯示延伸功能的名稱，接下來輸入的內容會交給這個延伸功能，它給出的建議顯示在下面。按 Return 交給延伸功能處理，⌘Return 在背景的新分頁中開啟，⌘⇧Return 或 ⌥Return 在前臺的新分頁中開啟。按 Esc，或者什麼都沒輸入時按刪除鍵，就會結束關鍵詞。兩個延伸功能用了同一個關鍵詞時，先安裝的那個優先；Zigzag 已經用來搜尋網站的關鍵詞，例如 YouTube 的「yt」，仍然歸那個網站。在私密瀏覽視窗中，只有允許在那裡使用的延伸功能的關鍵詞有效。「設定 › 延伸功能」裡不會再提示關鍵詞無法使用。感謝 [git-bhanu](https://github.com/git-bhanu)。([#324](https://github.com/ZigaoWang/zigzag/issues/324))

### 修正
- 固定一個群組時，整個群組會保持完整：固定成一個以群組名稱命名的資料夾，裡面的分頁按原順序放好，而不是每個分頁各自固定。取消固定其中任何一個網頁，整個群組都會回來。([#325](https://github.com/ZigaoWang/zigzag/issues/325))
- 在 YouTube 上按住 ⌘ 點影片，現在總會在新分頁開啟。以前有時會在目前分頁開啟，因為 YouTube 自己的腳本把連結接了過去。現在按住 ⌘ 點連結，不管網頁怎麼處理點一下，都會在新分頁開啟。感謝 [Lakeland97](https://github.com/Lakeland97)。([#317](https://github.com/ZigaoWang/zigzag/issues/317))
- 每個 PDF 都在自己單獨的輔助程序裡開啟，這本來是 0.9.2 要做到的：釋出的版本里所有 PDF 共用一個，同時開啟的 PDF 沒能彼此隔開。
- 延伸功能的右鍵選單能正常顯示錶情和符號了，例如 📋 和 ⌘，不會再變成「ðŸ「‹」這樣的亂碼。用背景腳本的延伸功能（大多數 Firefox 附加元件都是這樣）之前文字的編碼讀錯了。感謝 [mrfragger](https://github.com/mrfragger)。([#277](https://github.com/ZigaoWang/zigzag/issues/277))
- 只在你點一下它的那個分頁開啟側邊欄的延伸功能，例如 ChatGPT 的延伸功能，現在點它的按鈕就會開啟側邊欄，不會再點了沒反應。
- 來自其他 App 的連結現在預設在 Zigzag Mini 中開啟，就像 Arc 的 Little Arc。按 ⌘O 可以把網頁移到分頁裡，不想要的話可以在「設定 › Zigzag Mini」中關閉。第一次開啟時會有一條小提示說明這些，也可以直接點「改用分頁」。([#246](https://github.com/ZigaoWang/zigzag/issues/246))
- 網站設定有了自己的寬度，不再跟著側邊欄走，側邊欄很窄時裡面的文字不會再被截斷或換行。從側邊欄開啟時，側邊欄太窄它會延伸到網頁上；網址列在網頁上方時，它在地址下方以平常的寬度開啟。感謝 [Tuszy42](https://github.com/Tuszy42)。([#335](https://github.com/ZigaoWang/zigzag/issues/335))
- 需要較新 Chrome 的延伸功能（例如 Heylogin）可以從 Chrome 應用商店安裝了，不再顯示已下架：Zigzag 之前告訴商店自己是 Chrome 140。感謝 [datarip](https://github.com/datarip)。([#336](https://github.com/ZigaoWang/zigzag/issues/336))
- 從檔案匯入現在支援各個瀏覽器匯出的 bookmarks.html，Firefox、LibreWolf、Safari、Chrome 和 Edge 都可以。網頁會連同資料夾一起放進單獨的空間，和從這台 Mac 上的瀏覽器匯入一樣。感謝 [mrfragger](https://github.com/mrfragger)。([#330](https://github.com/ZigaoWang/zigzag/issues/330))
- 迷你播放器回到分頁的箭頭不會再沒反應了：它會在分頁現在所在的視窗裡找到它，並把那個視窗帶到前面；分頁已經在螢幕上時卡片會收起；分頁已經關掉時卡片會直接關閉。感謝 [Lakeland97](https://github.com/Lakeland97)。([#333](https://github.com/ZigaoWang/zigzag/issues/333))
- 延伸功能的彈出式視窗開啟時就會取得焦點，和 Chrome 一樣，所以按鈕的提示文字和停留效果馬上就會顯示。以前要先在彈出式視窗裡點一下才會出現。彈出式視窗關閉後，焦點回到你之前所在的網頁或輸入欄位。感謝 [mrfragger](https://github.com/mrfragger)。([#277](https://github.com/ZigaoWang/zigzag/issues/277))
- 頁內尋找現在能標出每一個符合，包括直接寫在按鈕裡、按彈性盒子排版的行裡或緊挨著塊元素的文字，例如 GitHub 議題清單裡的作者名。WebKit 不在這些地方畫醒目標示，所以符合只閃一下就沒了；現在這些符合會單獨標出來。網頁重新繪製的符合會在一秒內重新標出。感謝 [Lakeland97](https://github.com/Lakeland97)。([#329](https://github.com/ZigaoWang/zigzag/issues/329))
- Proton Pass 的彈出式視窗現在以完整大小開啟，能看到專案清單，不會再在搜尋列下面被截斷。以前在彈出式視窗裡，Proton 問自己是不是開在分頁裡時，Zigzag 回答的是你目前的分頁，於是它按一個並不存在的分頁去調整了大小。感謝 [JonasNowak](https://github.com/JonasNowak)。([#287](https://github.com/ZigaoWang/zigzag/issues/287))
- Proton Pass 現在會在登入輸入欄位裡顯示它的圖示，點輸入欄位時會列出你的登入資訊。以前它在網頁上的腳本還沒找到輸入欄位就停下了，因為它用到的一個瀏覽器函式（requestIdleCallback）WebKit 沒有，現在 Zigzag 像 Chrome 一樣給延伸功能提供這個函式。感謝 [JonasNowak](https://github.com/JonasNowak)。([#287](https://github.com/ZigaoWang/zigzag/issues/287))
- 延伸功能的彈出式視窗裡，圖示會像在 Chrome 裡那樣排列。以前 Zigzag 會把每個沒有自己寬度的圖示撐滿整行，緊挨著標題的圖示就把標題擠成了一行一個字，例如 Dashlane 的選單。現在圖示保持網頁給它的尺寸。([#340](https://github.com/ZigaoWang/zigzag/issues/340))
- 滑鼠側鍵的後退和前進在 Zigzag Mini 和已安裝的網頁 App 裡也能用了，不再只在瀏覽器視窗裡有效。感謝 [Tuszy42](https://github.com/Tuszy42)。([#345](https://github.com/ZigaoWang/zigzag/issues/345))
- 密碼管理器延伸功能的通行密鑰在網頁開啟期間會一直有效。以前 WebKit 可能丟掉網頁的通行密鑰物件，再換一個沒有延伸功能掛鉤的新物件，登入就交給了瀏覽器，而不是 Bitwarden 這類延伸功能。Zigzag 現在也會給 Strongbox 讓路，和 1Password、Bitwarden 一樣。感謝 [bkonia](https://github.com/bkonia)。([#344](https://github.com/ZigaoWang/zigzag/issues/344))
- 在空間之間輕掃時，視窗顏色會跟著手指從一個空間的顏色漸層到下一個，取消輕掃時會變回原來的顏色。以前要等手指鬆開，顏色才會變。
- 登入網頁在使用者名稱欄提供通行密鑰後（例如 GitHub），通行密鑰仍然可以正常使用。以前重新載入這樣的網頁，或者再次請求通行密鑰時，請求可能被拒絕，之後所有網站的通行密鑰都會直接失敗，沒有任何提示，直到重新啟動 Mac。如果你的通行密鑰現在已經失效，更新後請重新啟動一次 Mac。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#348](https://github.com/ZigaoWang/zigzag/issues/348))
- 在延伸功能彈出式視窗裡改的設定不會再自己變回去了。Strongbox 的「填充」開關每次點完顯示的都是點之前的狀態，重新開啟又反過來，因為 WebKit 有時會在延伸功能上一次儲存還沒完成時就先讀了儲存。現在每個延伸功能的儲存和讀取都按它呼叫的順序完成，和 Chrome 一樣。感謝 [bkonia](https://github.com/bkonia)。([#350](https://github.com/ZigaoWang/zigzag/issues/350))
- 按住群組的名字把整個分頁群組拖到固定分頁那裡，現在會把整組固定成一個資料夾，和「固定群組」、⌘D 一樣。之前群組那一行根本放不進去，鬆手後又回到分頁裡。單獨拖群組裡的一個分頁，還是隻固定那一個。感謝 [Lakeland97](https://github.com/Lakeland97)。([#325](https://github.com/ZigaoWang/zigzag/issues/325))
- 按住 ⇧ 點連結仍然交給網頁處理，所以在一排本身是連結的行上按住 ⇧ 選取一段，和以前一樣好用；但網頁如果隨後把目前分頁送到這個連結，例如 GitHub 的檔案清單，它會在「速覽」卡片中開啟，不再移動目前分頁。按住 ⌥ 也一樣：網頁原本會跳轉的連結改為下載。感謝 [Lakeland97](https://github.com/Lakeland97)。([#322](https://github.com/ZigaoWang/zigzag/issues/322))
- Zigzag 啟動後第一次按 ⌘, 會馬上開啟設定，不再要等好幾秒。以前開啟設定時會把每個部分要列的內容都讀一遍，例如網站資料、延伸功能和已安裝的 App；現在只在你第一次開啟某個部分或搜尋時才讀取。感謝 [Lakeland97](https://github.com/Lakeland97)。([#357](https://github.com/ZigaoWang/zigzag/issues/357))
- 固定分頁收起時，開啟著的固定網頁會顯示在所在資料夾的名字下面，和展開時一樣縮排，而不是一個個單獨列出。以前收起時固定一個群組，看起來像散成了幾個單獨的固定分頁；現在會顯示成它那一個資料夾。沒有開啟網頁的資料夾仍然隱藏。感謝 [Lakeland97](https://github.com/Lakeland97)。([#325](https://github.com/ZigaoWang/zigzag/issues/325))
- 像 YouMind 這樣在背景檢查登入狀態的延伸功能，在它的網站上登入後就能認出你已登入，和在 Chrome 裡一樣。延伸功能向自己的網站查詢帳號時如果沒寫明要帶上 Cookie，WebKit 會漏掉網站的 SameSite Cookie，而大多數登入用的正是這種 Cookie，所以延伸功能一直停在登入網頁。
- 安裝為 App 的 YouTube Music，視窗被其他視窗擋住或在另一個桌面上時，也會接著播下一首了。以前被擋住的視窗裡的網頁會被當成隱藏，下一首開始不了，所以每首歌放完就停住。現在正在播放聲音、又沒有在放影片畫面的網頁，在視窗被擋住時仍算作顯示在螢幕上，安靜 30 秒後才不再這樣，瀏覽器視窗裡也一樣；被擋住的視窗裡正在播放的影片仍會被當成隱藏，不會一直繪製畫面。感謝 [Lakeland97](https://github.com/Lakeland97)。([#199](https://github.com/ZigaoWang/zigzag/issues/199))
- 隱藏側邊欄時，在背景新分頁中開啟的連結不再顯示提示，而是直接顯示新分頁在側邊欄裡的那一行。它會從側邊欄那一側滑出來，出現在這個分頁在清單裡的位置，停一會兒再滑回去。每個連結都有自己的一行，連著開啟好幾個也一樣；網頁載入時，這一行會跟著顯示網頁的標題和載入動畫，不再只顯示網站的名字。點一下某一行就切到那個分頁，滑鼠停在上面它們就不會收回去。感謝 [Lakeland97](https://github.com/Lakeland97)。([#272](https://github.com/ZigaoWang/zigzag/issues/272))
- 已固定的分頁或收藏的網頁載入後，外框淡了很多，只是輕輕提示，不再像一個框，深色模式下尤其明顯。感謝 [drewbeck](https://github.com/drewbeck)。([#351](https://github.com/ZigaoWang/zigzag/issues/351))
- 分頁的聲音按鈕現在緊跟在標題後面，和最後一個字隔一個空格，大小和文字一樣並落在文字的行上，不再放在行尾 × 的位置。靜音和播放時喇叭的位置一樣。只在網頁播放聲音或已靜音時顯示，點一下可以靜音或取消靜音。收藏則在圖示角上顯示一個小標記。
- 匯入的資料夾一開始都是摺疊的，有上百個資料夾的書籤檔案不會再要滾很久。你原來就有的資料夾保持不變。感謝 [mrfragger](https://github.com/mrfragger)。([#343](https://github.com/ZigaoWang/zigzag/issues/343))
- 「全部在分頁中開啟」會把資料夾裡的網頁作為新分頁開啟，放在新分頁該去的位置，而且都會馬上開始載入，切過去時就已經好了。以前它是在原處開啟固定分頁，看起來像什麼都沒發生。固定分頁保持不變，⌘Z 仍然會關掉這些新分頁。感謝 [mrfragger](https://github.com/mrfragger)。([#343](https://github.com/ZigaoWang/zigzag/issues/343))
- 在設定為總是顯示捲軸的 Mac 上，速覽裡的捲軸重新變細，不再沿著卡片邊緣出現一條寬寬的灰色捲軸。自己設定了捲軸樣式的網頁保持原樣；捲軸只在捲動時顯示的 Mac 上，以及在分頁裡，網頁仍用系統自己的捲軸，和 Safari 一樣。
- 速覽開啟時，下面的網頁不會再對滑鼠指標有反應。以前在速覽卡片上移動指標，會讓下面網頁的連結被停留、影片預覽開始播放，底部顯示的連結也可能是下面網頁的；現在只有速覽裡的網頁能感知到指標，和在分頁裡一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#374](https://github.com/ZigaoWang/zigzag/issues/374))
- 用雙指捏合放大網頁後，或網頁比視窗稍寬時，左右輕掃會先捲動網頁，不再直接後退或前進。和 Safari 一樣，只有輕掃開始時網頁已經在邊緣，才會後退或前進。後退和前進現在也要掃得更遠，或者快速一掃；箭頭外圈會隨著輕掃逐漸填滿，鬆手就會跳轉時完全填滿，鬆手前停下或掃回去就會取消。感謝 [frarees](https://github.com/frarees)。([#377](https://github.com/ZigaoWang/zigzag/issues/377))
- 彈出式視窗裡網頁自己的「列印」按鈕能用了，例如 Apple Store 發票上的那個；在彈出式視窗、Zigzag Mini 和已安裝的 App 裡按 ⌘P 也能列印了。以前彈出式視窗不回應網頁的列印請求，「檔案 › 列印」在這些視窗裡也找不到要列印的網頁，只會發出提示音。
- 密碼選單裡的「密碼…」每次都能開啟 Mac 的密碼清單，點別處或按 Esc 就會關上。以前它可能剛開啟就關掉，之後再也打不開，或者一直停在網頁上，關了又冒出來。感謝 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 停在「設定 › 開發者」的分頁切換走時，Zigzag 不會再卡住一兩秒了。之前分頁的預覽會把每個功能旗標的開關和陰影都畫一遍，連滾到看不見的也一樣，而且每一行都會把自己的開關量好幾次。感謝 [hungraw](https://github.com/hungraw)。([#379](https://github.com/ZigaoWang/zigzag/issues/379))
- Zigzag Mini 頂欄的按鈕之間留出了間距，停留時的底色不會再連成一片；在那裡編輯網址時，輸入欄位也只佔空間名稱和按鈕之間的位置，不會再蓋住它們。視窗很窄時，輸入期間按鈕會先讓開。彈出式視窗和已安裝的 App 裡的按鈕也一樣留出了間距。
- 「網站設定」裡的「保留 Cookie」只在「設定 › 隱私」裡開啟「結束 Zigzag 時清除 Cookie」時才顯示。沒開啟時，除非你按「清除 Cookie…」，否則什麼都不會清除，這個開關看起來像沒用；這種情況下用設定裡的「為這些網站保留 Cookie」清單就行。「網站設定」開著的時候切換這個設定，它會馬上跟著變。感謝 [Lakeland97](https://github.com/Lakeland97)。([#383](https://github.com/ZigaoWang/zigzag/issues/383))
- 開啟深色網頁後，被 Zigzag 畫成深色的網頁（例如 Shopify 的結帳頁）上方的欄也是深色的，不會再變成白色。以前網頁有一部分樣式沒能變暗時，下面那層白色背景決定了欄的顏色，雖然網頁本身看起來是深色的。感謝 [Lakeland97](https://github.com/Lakeland97)。([#250](https://github.com/ZigaoWang/zigzag/issues/250))
- 在白色或很淺的空間裡，滑鼠移到側邊欄的按鈕和行上或按下時也能看出來了。以前的醒目標示是一層白色，在白色上看不見；現在白天是空間顏色稍深一點的樣子，在每種空間顏色上都差不多清楚，晚上也更清楚一點。
- 點側邊欄底部的空間圖示時，圖示不會再往下移了。滑鼠移上去和按下時的樣子和旁邊的按鈕一樣，按下時也是從中間稍微縮一點。
- 傳送到服務的下載規則，現在先寫地址，方法放在後面的括號裡，例如「以 .torrent 結尾的檔案交給 127.0.0.1（load.start）」，不再是「load.start · 127.0.0.1」。網頁上方的提示也這樣寫，規則下面網站保留的選取顯示為「youtube.com：轉交」。感謝 [Lakeland97](https://github.com/Lakeland97)。([#367](https://github.com/ZigaoWang/zigzag/issues/367))
- 「網站設定」和「設定 › 隱私 › 網站」裡的全螢幕開關改名為「全螢幕時保留在視窗內」，不再叫「全螢幕只填滿網頁」；「網站設定」裡開關下面會寫明現在在這個網站上會怎樣：「影片只鋪滿網頁，不佔滿螢幕」或「影片鋪滿整個螢幕」。感謝 [Lakeland97](https://github.com/Lakeland97)。([#385](https://github.com/ZigaoWang/zigzag/issues/385))
- 密碼延伸功能可以從自己的彈出式視窗填寫網站自身的登入框（HTTP 基本認證）了。以前 Zigzag 的登入框出現後，再在延伸功能裡選登入資訊不會有任何反應；現在登入框還開著時，第一個由延伸功能給出的使用者名稱和密碼會直接登入並關掉登入框。感謝 [Tuszy42](https://github.com/Tuszy42)。([#387](https://github.com/ZigaoWang/zigzag/issues/387))
- 延伸功能在速覽裡的網頁上和在分頁裡一樣好用了。以前速覽裡的網頁對延伸功能來說不算分頁，像 SponsorBlock 這樣的延伸功能能在網頁上執行，卻收不到背景的回覆，也不知道自己在哪個分頁裡。現在它是所在視窗的一個分頁，速覽開啟時就是目前分頁，開啟、變化和關閉時延伸功能都會知道；「作為分頁開啟」後仍是同一個分頁。在私密瀏覽視窗中，只有你允許的延伸功能能看到它。感謝 [Lakeland97](https://github.com/Lakeland97)。([#374](https://github.com/ZigaoWang/zigzag/issues/374))
- 同一個網站在每個分頁、固定分頁、收藏和 Zigzag Mini 裡顯示的圖示都一樣了。以前兩個 GitHub 分頁可能一個顯示章魚貓，另一個顯示 GitHub 的圓角主螢幕圖示，取決於哪個先載入。現在網站自己的圖示總是優先於主螢幕圖示，主螢幕圖示只在網站沒有自己的圖示時才用；網頁換了圖示（例如 GitHub 在深色模式下會換），分頁上的圖示也會跟著換。([#386](https://github.com/ZigaoWang/zigzag/issues/386))
- 在側邊欄裡選中幾個分頁後按住 Delete 鍵，只會關閉它們一次，剩下的按鍵不會再傳到網頁裡，以免刪掉文字框裡的文字。側邊欄裡的 Delete 鍵只對用 ⌘ 或 ⇧ 點一下選中的行起作用；普通點一下一個分頁後，按鍵仍然交給網頁，要關閉它請按 ⌘W。感謝 [Lakeland97](https://github.com/Lakeland97)。([#375](https://github.com/ZigaoWang/zigzag/issues/375))
- 你在警告頁上為本機伺服器信任的憑證，會記在「設定 › 開發者」裡。清單旁邊的「新增網站…」會開啟一個本地 HTTPS 伺服器，讓你在警告頁上信任它。每個連接埠單獨記住，所以一台 NAS 上的多個 HTTPS 服務各有一份信任記錄。透過網路位址存取的 NAS 或容器不用每次啟動都再問一遍。網頁仍然顯示為不安全。點伺服器旁邊的「移除」會重新顯示警告。公開網站的憑證信任仍然只在本次啟動中有效。感謝 [datarip](https://github.com/datarip)。([#400](https://github.com/ZigaoWang/zigzag/issues/400))
- 網站存取權限設為「在你點一下它時」或「在特定網站上」的延伸功能，不會再在其他網站上執行。以前延伸功能執行時改了它的網站存取權限，它的內容腳本仍會在所有網站上執行，直到 Zigzag 重新啟動。現在「在你點一下它時」只把你點一下它的那個分頁交給延伸功能，直到這個分頁去了別的網站或被關掉，和 Chrome 一樣，不再記住你點一下過它的每個網站。從延伸功能的網站存取權限裡去掉網站時，延伸功能會重新啟動；為某個網站關閉延伸功能不會讓延伸功能重新啟動。它的背景只能和這台 Mac 以及它現在能存取的網站建立 WebSocket 連線。
- 「設定 › 開發者」裡的清單從「新增」按鈕到第一行選項的間距現在保持一致。「開發者模式中的網站」以前比「網頁大小」更近。感謝 [datarip](https://github.com/datarip)。([#396](https://github.com/ZigaoWang/zigzag/issues/396))
- 同一地址上的多個服務各自保留自己的圖示。同一台伺服器上不同埠的兩個應用會在各自的分頁顯示自己的圖示。以前最後開啟的那個會把圖示用到這個地址的所有分頁上。感謝 [datarip](https://github.com/datarip)。([#398](https://github.com/ZigaoWang/zigzag/issues/398))
- 在設定裡搜尋時不再卡頓，切換到「設定 › 鍵盤快速鍵」時也更快了。之前每次都會重新產生所有鍵盤快速鍵的行。感謝 [hungraw](https://github.com/hungraw)。([#402](https://github.com/ZigaoWang/zigzag/issues/402))
- 像 SingleFile 這樣的延伸功能，可以把它在自己的隱藏網頁裡產生的網頁儲存下來了。延伸功能用 blob 地址產生的檔案，以前是從 Zigzag 自己的網頁開始下載的，WebKit 不允許那個網頁讀取它，下載就中斷了，延伸功能會把它當成錯誤提示出來。現在下載從延伸功能自己的網頁開始，能照常儲存。感謝 [datarip](https://github.com/datarip)。([#407](https://github.com/ZigaoWang/zigzag/issues/407))
- 網站在網頁上彈出的詢問，例如帶「好」和「取消」的「github.com 提示」、登入框或選取憑證，現在會跟著下面的網頁變成淺色或深色，和相機、位置的請求卡片一樣。以前在淺色的空間裡，深色網站彈出的詢問還是白色的；詢問顯示時網頁變了，它也會跟著變。感謝 [Lakeland97](https://github.com/Lakeland97)。([#300](https://github.com/ZigaoWang/zigzag/issues/300))
- Passbolt 能正常啟動了，點一下它的工具列按鈕也有反應了。有些延伸功能的背景放在一個資料夾裡，並按名稱載入同一資料夾裡的其他腳本，Passbolt 就是這樣。在 Zigzag 裡它們找不到這些腳本，背景一直沒能啟動，點一下按鈕也就沒反應。現在它們會從背景自己的資料夾載入，和在 Chrome 裡一樣。感謝 [bkonia](https://github.com/bkonia)。([#393](https://github.com/ZigaoWang/zigzag/issues/393))
- 全螢幕不太會再卡在一半了（視窗能被拖移、也看不到視窗按鈕）。macOS 還在把視窗切進或切出全螢幕時，Zigzag 不再去挪視窗按鈕；如果 macOS 沒能進入全螢幕，視窗會恢復平常的標題列和按鈕。感謝 [Lakeland97](https://github.com/Lakeland97)。([#401](https://github.com/ZigaoWang/zigzag/issues/401))
- 在延伸功能的右鍵選單裡固定延伸功能；點一下延伸功能的圖示總是會開啟它。以前「網站設定」裡每個延伸功能圖示的角上有個小小的固定按鈕，想開啟延伸功能時常常點成了固定。現在「固定到網址列」放在選單最前面，已固定的延伸功能會顯示一個小圖釘標記，點在標記上也是開啟延伸功能。
- 側邊欄裡分割顯示那一行的 × 現在只關閉它所在的那一頁，和 Arc 一樣，不再把整個分割顯示都關掉。× 出現在你指著的那一部分上，沒指著時在你正在用的那一頁上；那個分頁關閉後，另一個會作為單獨的分頁留在原來分割顯示那一行的位置。用滑鼠中鍵點一下也只關閉指標下的那一頁。要全部關閉，可以在這一行的右鍵選單裡選「關閉整個分割顯示」；按 ⌘Z 會把關掉的網頁放回分割顯示裡。([#404](https://github.com/ZigaoWang/zigzag/issues/404))
- ⌥⌘↓ 和 ⌥⌘↑，以及 ⇧⌘] 和 ⇧⌘[，會去側邊欄裡你看到的下一行或上一行，到頭了就繞回另一端，和 Chrome、Arc 一樣。以前它們按固定分頁儲存的順序走，而不是顯示的順序，還會走進合上的資料夾裡的網頁和摺疊起來的群組裡的分頁，分割顯示的兩個網頁要各走一次，沒開啟的固定分頁則被跳過。現在一個分割顯示只算一站，回到它時顯示你上次在用的那一頁。([#403](https://github.com/ZigaoWang/zigzag/issues/403))
- 「顯示 › 開發者」裡多了「在網頁上方顯示工具」和「隱藏網頁上方的工具」，和「設定 › 開發者 › 在網頁上方顯示工具」是同一個開關，控制開發者模式下網頁上方那條工具列：複製連結、主控台、檢查元素、網頁外觀和尺寸、重新載入和 ⋯。在設定裡搜尋「工具列」也能找到它。這條工具列只在開發者模式的網頁單獨顯示時出現；分割顯示時，每個網頁的工具在它的「網站設定」裡。([#405](https://github.com/ZigaoWang/zigzag/issues/405))
- 搜尋列關著的時候按 ⌘G 或 ⇧⌘G，會重新開啟搜尋列，跳到下一個或上一個符合的結果。以前按 ⌘G 會跳過一個。
- 網頁裡嵌的框架中的連結，按住 ⌘ 點一下或用中鍵點一下，現在也會在新分頁開啟：預設在背景，按住 ⇧ 就在前臺，和網頁其他地方一樣。以前會直接在框架裡開啟。普通點一下還是在框架裡開啟。
- 在霧面玻璃的空間裡，120 Hz 螢幕上的捲動和動畫流暢了。以前這種空間的視窗是透明的，而 macOS 每秒只把透明視窗上屏 80 次，所以捲動一頓一頓的；現在只有透明玻璃需要透明視窗，霧面空間看起來不變，並按螢幕的完整重新整理率上屏。感謝 [FammasMaz](https://github.com/FammasMaz)。([#394](https://github.com/ZigaoWang/zigzag/issues/394))
- 網站請求顯示通知，或者使用你的相機、麥克風、位置時，「記住對此網站的選取」預設是勾上的，所以選「允許」或「不允許」都會對這個網站一直有效，和 Chrome 一樣。以前預設不勾，答案只管到網頁重新載入為止：Gmail 和 Slack 的通知重新載入後就沒了，視訊通話網站每次開啟都要再問一次相機。取消勾選就只對這個網頁有效。已經儲存的選取保持不變，私密瀏覽視窗也照樣什麼都不記。([#410](https://github.com/ZigaoWang/zigzag/issues/410))
- ⇧⌘R 現在是重新載入並忽略快取，和 Chrome、Arc 一樣，「顯示閱讀器」改成了 ⌥⌘R；以前和 Safari 一樣，兩個是反過來的。安裝為 App 的網站裡，「重新載入並忽略快取」也改成了 ⇧⌘R。你在「設定 › 鍵盤快速鍵」裡改過的鍵盤快速鍵保持不變；如果你已經把 ⇧⌘R 或 ⌥⌘R 給了別的操作，它們還是歸那個操作。([#413](https://github.com/ZigaoWang/zigzag/issues/413))
- 關閉目前分頁後，會轉到它下面的分頁，在最後一個時轉到上面的，和 Chrome 一樣。如果這個分頁是從另一個網頁開啟的，而你之後還沒切換過分頁，就轉到那個網頁開啟的下一個分頁，沒有的話就回到那個網頁。以前不管多久之前開啟的，都會回到開啟它的網頁，否則回到你之前看的那個分頁，所以用 ⌘W 一個個看完搜尋結果時總是回到搜尋頁，關掉在背景開啟的連結時可能會跳到最後開啟的那個連結。把目前分頁移到另一個空間、另一個視窗或 Zigzag Mini 時，也按同樣的方式轉過去。固定分頁和收藏關閉時和以前一樣。([#412](https://github.com/ZigaoWang/zigzag/issues/412))
- ⇧⌘T 會重新開啟你在 Zigzag 裡最後關閉的東西，不管是一個分頁還是整個視窗，和 Chrome 一樣。分頁會回到它原來的視窗，那個視窗已經關了的話就回到你目前的視窗；只有在沒有可以重新開啟的東西時，它才會變灰。以前它只會重新開啟目前視窗裡關掉的分頁，所以只要還開著別的視窗，就打不開關掉的視窗，在沒有關過分頁的視窗裡也是灰的。「瀏覽記錄 › 重新開啟已關閉的視窗」仍然保留。私密瀏覽視窗只會重新開啟它自己的分頁，私密瀏覽視窗裡的東西也絕不會在別的視窗裡重新開啟。([#411](https://github.com/ZigaoWang/zigzag/issues/411))
- 網頁貼著視窗邊緣時，分割顯示裡的網頁靠得更近了：間距從 8 點縮小到 4 點，延伸功能的側邊面板也一樣近。分隔線還是和以前一樣好拖。網頁帶邊框時，間距仍然和網頁四周的邊距一樣。
- 指向或按下圖示按鈕時的醒目標示，在任何顏色的空間裡都看得清了，包括黑色和其他很深的顏色，以前在這些空間裡幾乎看不出來。側邊欄的按鈕、空間按鈕、分割顯示網頁頂欄、預覽、Zigzag Mini、彈出式視窗、安裝為 App 的網站，還有各個面板和設定裡的圖示按鈕，都用同一條規則：一層白色或黑色，深淺剛好能從下面的顏色裡顯出來，按下時再深一點。
- 細長的圓角輸入欄位兩端又是圓的了，例如在 Zigzag Mini 頂欄裡編輯的地址。以前它的圓角比高度的一半還大，所以兩端是尖的。
- 側邊欄裡分割顯示那一行的 × 現在顯示在它要關閉的那一頁裡面。指標移到某一頁上，那一部分會亮起來，並出現它自己的 ×，提示寫著「關閉」和那一頁的標題；在你正在用的那一行，× 顯示在你正在用的那一頁上。以前它單獨顯示在這一行的末尾，看起來像是會關掉整個分割顯示。某一部分太窄、放不下圖示和 × 時，指標移上去 × 會顯示在圖示的位置。
- 點分割顯示裡某一頁頂欄上的地址，現在會在地址原來的位置、按原來的大小編輯，顏色跟著這一頁的深淺，和 Zigzag Mini 的頂欄一樣。以前不管網頁是什麼顏色，都會彈出一個更高的白色框，蓋住頂欄上的按鈕。
- 點彈出式視窗的地址時，地址會顯示在和 Zigzag Mini、分割顯示頂欄一樣的網址欄位裡並被選中，字型和選中顏色也一樣，不再是一行普通文字。
- 輕掃後退或前進時，箭頭填滿那一下觸控板只震一次，不管掃得多快。以前用中等速度輕掃，箭頭會在快要鬆手就跳轉的位置反覆填滿又變空，每次都震一下。現在填滿後會一直保持，直到往回掃一點，或者快速一掃後停在半路，鬆手的結果和箭頭顯示的一致。感謝 [frarees](https://github.com/frarees)。([#377](https://github.com/ZigaoWang/zigzag/issues/377))
- OldTwitter 在 x.com 上又能用了。它給請求籤名時要用到一個沙箱網頁，而 WebKit 裡 X 的安全策略會擋住它；現在 Zigzag 會把延伸功能自己的沙箱腳本放在一個獨立的內容環境裡執行，這個環境拿不到延伸功能 API，網站自己的安全策略保持不變。感謝 [datarip](https://github.com/datarip)。([#417](https://github.com/ZigaoWang/zigzag/issues/417))
- 密碼選單裡的「密碼…」第一次點一下就有效，會直接在欄位旁開啟 Mac 的密碼清單，不再先閃出一個 macOS 自己的「密碼」小選單。連按兩下也不會再把游標放進下一個欄位，或者把清單開啟在螢幕角落。捲動網頁、前進或後退、切換分頁、移動視窗或調整視窗大小時，清單會關上，和 Safari 一樣。現在選單一出現，「密碼…」就能點；填寫登入資訊的那幾行仍然要等半秒，免得網頁讓你在點別處時選中它。感謝 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 在四個網頁的分割顯示裡，按住 ⇧ 拖移上下網頁之間的分隔線，只會移動指標這一側的那一段，這樣一個網頁可以比旁邊的網頁更高或更矮，和 ⇧ 拖移左右之間的分隔線一樣。一次只能分開一條線：另一條已經分開時，按住 ⇧ 也會移動整條線。分開的一段會吸附到中間或另一段，看哪個更近，參考線會顯示它會停在哪裡。感謝 [Lakeland97](https://github.com/Lakeland97)。([#426](https://github.com/ZigaoWang/zigzag/issues/426))
- 連結的右鍵選單現在和 Chrome 一樣，第一項是「在新分頁中開啟連結」，然後是新視窗、私密瀏覽視窗和速覽。「開啟連結」會在目前分頁開啟，和直接點一下一樣，現在放到它們下面，不再排在第一。感謝 [retorquere](https://github.com/retorquere)。([#419](https://github.com/ZigaoWang/zigzag/issues/419))
- 側邊欄底部的空間圖示對齊了。每個圖示都在按鍵正中，大小一致，火焰、書本和星星看起來是整齊的一排，表情符號也不再比符號偏高或偏低。
- 收藏的圖示在任何側邊欄寬度下都保持正方形並居中，不會再大出一點、偏開半個點。
- 網站設定裡延伸功能網格的圖示都對齊到整點，第一行下面的圖示也和第一行一樣清晰。
- 「設定 › 隱私 › 網站權限」又會在標題下面直接列出網站了。beta 6 裡這個清單被畫到了整整一個清單高度之下、第二個「網站權限」標題下面，看起來像是空的，「允許網站存取這台 Mac 上的 App」開關也不見了。現在在網站設定裡改的選項，設定開著時也會馬上顯示出來，不管在哪個視窗。感謝 [Lakeland97](https://github.com/Lakeland97)。([#420](https://github.com/ZigaoWang/zigzag/issues/420))
- 分割顯示那一行裡，如果某個網頁的位置放不下標題和揚聲器，揚聲器會變成網頁圖示角上的小標記，和收藏裡的一樣，這樣標題能留住，揚聲器也和圖示對齊。點一下它仍然可以靜音或取消靜音。只顯示圖示的部分，滑鼠指向時會在角上顯示收藏那樣的小 ×，不再用 × 替換圖示，圖示和揚聲器都會留著。
- 在 macOS 26 及更早版本上，從 Mac 的「密碼」清單裡選一個登入資訊，使用者名稱也會一起填好，不再只填密碼。感謝 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 在 macOS 26 及更早版本上，捲動網頁、後退或前進、點一下別處時，Mac 的「密碼」清單會關閉；每次開啟它，搜尋列都能輸入，不再只有第一次可以。感謝 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 輸入欄位下的密碼選單在你開始捲動時就會隱藏，滑鼠停在選單上也一樣，不再等捲動結束才消失。點一下選單已經開啟的那個輸入欄位，選單會保持開啟，不再關掉又重新開啟。感謝 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 「1Password 正在它的 App 中等你」的提示，現在只在你剛用過 1Password 之後出現：點了它的按鈕、在它的彈出式視窗裡操作、用了它的鍵盤快速鍵，或者正在填登入欄。提示只出現在你操作的那個視窗。Mac 喚醒或延伸功能重新啟動後 1Password 自己重新連線時，不會再在你做別的事時彈出來。
- 「設定 › 延伸功能」和延伸功能選單裡的「取得延伸功能」除了 Chrome 線上應用程式商店，現在也能開啟 Firefox 附加元件；還沒有延伸功能時，設定裡也會提到這兩個地方。在 addons.mozilla.org 的延伸功能網頁上，安裝按鈕會和 Chrome 線上應用程式商店的一樣顯示「新增到 Zigzag」，不再是「新增到 Firefox」。感謝 [Lakeland97](https://github.com/Lakeland97)。([#423](https://github.com/ZigaoWang/zigzag/issues/423), [#424](https://github.com/ZigaoWang/zigzag/issues/424))
- 在 addons.mozilla.org 上點「新增到 Firefox」，每次都會開啟安裝面板。Zigzag 現在在你點一下的那一刻就檢查這次點一下和 Firefox 附加元件公佈的檔案，不再等檔案開始下載時才檢查；那時分頁的網址可能已經變了，.xpi 就會落到「下載」裡。商店沒有回應時會再問一次，還是沒有回應就會提示原因，不會把檔案存下來。感謝 [Lakeland97](https://github.com/Lakeland97)。([#429](https://github.com/ZigaoWang/zigzag/issues/429))
- 從 addons.mozilla.org 新增延伸功能時，只會在安裝面板裡問一次，和 Chrome 線上應用程式商店一樣，不再先問是否允許這個網站下載檔案。這個網站或其他網站的其他下載仍然照舊詢問，你為這個網站選的「阻擋」也仍然有效。感謝 [Lakeland97](https://github.com/Lakeland97)。([#428](https://github.com/ZigaoWang/zigzag/issues/428))
- 下載面板的寬度夠放下它自己的文字了。側邊欄很窄時，「開啟下載資料夾」不會再被截成「…」，下載項下面的狀態也能完整顯示；需要時面板會稍微伸到網頁上。很長的檔名仍然在中間省略。感謝 [Lakeland97](https://github.com/Lakeland97)。([#430](https://github.com/ZigaoWang/zigzag/issues/430))
- ⌥⌘← 和 ⌥⌘→ 現在總是切換空間，即使網頁自己也用這兩個鍵，和切換分頁、視窗的鍵一樣。以前用到這兩個鍵的網頁會先拿到它們，空間不會切換。
- 「關閉下方的分頁」出現在「設定 › 鍵盤快速鍵」裡了，可以給它設一個鍵盤快速鍵。它本來就該在那裡，但之前被漏掉了，所以一直沒法設。
- 聲音停了之後，分頁上的揚聲器會消失。像 TikTok 嵌入的播放器這樣，影片的聲音經過網頁自己的音訊處理時，暫停後很久揚聲器還一直亮著，其實什麼都沒在播放，側邊欄底部的卡片也一直是它，而不是真正在播放的分頁；這時分頁也沒法休眠，好像還在播放一樣。
- 瀏覽器放一陣子之後，1Password 在登入框裡的選單又能彈出來了，像 Apple 這樣分步登入的網站，下一步也會填好密碼。它的背景停下以後，網頁再找它時有時不會重新啟動，選單和填寫就一直等著，直到你點一下 1Password 的按鈕。現在網頁的訊息沒有回應時，Zigzag 會把背景啟動起來，所有延伸功能都一樣。
- 在網頁的搜尋框或其他普通輸入欄位裡打字時，不會再彈出「1Password 正在它的 App 裡等你」的提示。只有剛用過 1Password 本身時才會出現：點了它的按鈕、用了它在網頁裡的選單，或者在登入或密碼輸入欄位裡。
- 快速一掃讓後退或前進箭頭填滿後，手指停下時，外圈不會再從滿圈跳回一半。現在外圈只跟著掃過的距離走，箭頭變成實心才表示鬆手就會跳轉，快速一掃後停在半路只會讓實心消失。感謝 [frarees](https://github.com/frarees)。([#377](https://github.com/ZigaoWang/zigzag/issues/377))
- 私密瀏覽視窗不再把網頁加入收藏，也不再給固定分頁和它們的資料夾改名、封存或移動，你儲存的網頁保持原樣。
- 按網站路徑設定的空間規則現在也適用於這個網站的 www. 地址，和整個網域名稱的規則一樣：github.com/org1 也會符合 www.github.com/org1，寫了 www. 的規則也會符合不帶 www. 的地址。
- 空間編輯器會說明「透明」玻璃為什麼顯示成了「霧面」：使用電池或在低耗電模式下，「玻璃」下方會有一行說明，接上電源或關閉低耗電模式後就會消失。
- 從視窗右側的按鈕開啟的選單（例如「設定 › 延伸功能」裡的「取得延伸功能」）現在向內展開，和按鈕右邊緣對齊，不再超出按鈕。
- 從工具列按鈕登入 Passbolt 能成功了，不會再轉一會兒後提示「Authentication is required to continue」。Passbolt 用表單資料傳送登入請求，Zigzag 把這類請求交給了 WebKit，而 WebKit 丟掉了 Passbolt 伺服器返回的工作階段 Cookie，所以下一個請求被當成未登入。現在延伸功能向它有權存取的網站傳送表單資料、檔案等非文字內容時，也會帶上並儲存這個網站的 Cookie，和文字請求以及 Chrome 裡一樣。感謝 [bkonia](https://github.com/bkonia)。([#393](https://github.com/ZigaoWang/zigzag/issues/393))
- 會列出已開啟分頁的延伸功能，現在能看到一個視窗裡所有空間的分頁，和 Chrome 列出視窗裡的所有分頁一樣。以前它們只能看到目前空間的分頁；目前空間屬於另一個個人資料時，則一個也看不到，所以要找自己的網頁或目前分頁的延伸功能可能什麼都找不到。私密瀏覽視窗裡的分頁仍然只會列給允許在私密瀏覽視窗中執行的延伸功能，它的地址和標題也仍然只給有權讀取的延伸功能。對視窗裡所有分頁操作的延伸功能，例如關閉重複分頁或儲存全部分頁的延伸功能，現在也會作用到這個視窗裡其他空間的分頁，和 Chrome 裡一樣。
- 在 macOS 26 及更早版本上，從 Mac 的「密碼」清單裡選一個登入資訊，使用者名稱和密碼都會填好。macOS 只會把使用者名稱填進它和密碼欄配成一對的欄位，而 Zigzag 蓋在網頁上的那個欄位從沒被配上，所以只填了密碼。感謝 [frarees](https://github.com/frarees)。([#378](https://github.com/ZigaoWang/zigzag/issues/378))
- 目前分頁在「固定」和「分頁」之間移動後（例如點星標把它固定），會恢復它自己那層淡淡的陰影。以前移動時浮起來用的陰影會留下來，更大更深，還可能和這一行分開，飄在它下面。
- 空間編輯器色輪上漸層的兩個圓點又都能拖了。兩種很淺的顏色挨在中間時，按第二個點會抓成第一個；現在離滑鼠近的那個點才會動。
- 在空間編輯器裡點「自訂」色塊，色輪和「明暗」一定會出來。以前它們已經展開時再點一下會收起來，下面「效果」又開著，就看不出怎麼再開啟了。
- 空間編輯器會在你開啟它的地方旁邊出現。以前在側邊欄頂部空間名字的選單裡點「編輯空間…」，它卻跑到底部空間圖示那裡；現在就出現在名字旁邊。從空間圖示或 + 開啟還是從底部升起來，從選單列或指令列開啟就在空間名字旁邊。色輪和「效果」都展開、編輯器很高的時候也不會超出視窗，視窗矮的時候色輪會稍微縮小一點。
- 側邊欄裡的右鍵選單（分頁、固定分頁、資料夾、收藏、分割顯示和空間）現在都是 Zigzag 自己的選單，和 + 按鈕、空白處右鍵的選單一樣，每一項都有圖示，也會顯示你設定的鍵盤快速鍵。「移到」這類清單會在旁邊展開。
- 網站設定面板四邊留白一樣了，上下間距也整齊了。以前最後一行下面的空只有兩邊的一半左右；現在上下左右一樣寬，各部分之間距離一樣，「此網站」和「延伸功能」這兩個小標題離下面的行也一樣近。⋯ 按鈕、箭頭和折起來的延伸功能圖示都和開關的右邊對齊。
- 側邊欄選單和網站控制裡「變更圖示」的笑臉圖示在深色模式下也是線條樣式，和旁邊的圖示一致。macOS 在深色模式下會把那個笑臉畫成實心，看起來像一個灰色圓片。
- 在視窗靠下的位置點右鍵，選單只會往上挪到剛好放得下，和 macOS 自己的選單一樣，不會整個翻到滑鼠上方。最上面的幾項一律在滑鼠旁邊，不管在哪裡點，「分開分割顯示」「重新載入網頁」都只要動一下滑鼠。
- 圖示面板底部的「選取圖片…」和「使用網站圖示」現在和上面的搜尋框對齊，下面留的邊距也和左右一樣。以前滑鼠移上去時的底色會伸到面板邊上，幾乎碰到下面的圓角。
- 按住 ⌘ 或 ⌃ 時出現的數字，在你繼續按住並按 ⌘1–⌘9 或 ⌃1–⌃9 時會一直留著，跟著你去的分頁或空間更新，方便接著按下一個。以前按第一個數字就消失了。按別的鍵、點一下或鬆開時仍會馬上消失，快速按 ⌘1 也不會出現數字。
- 按鈕裡的圖示現在按像素居中，不會再對齊到整點而偏半個點。
- 分割顯示時每個網頁頂欄上的重新整理按鈕和前進、後退對齊了，不會再偏低一點。
- 分割顯示網頁頂欄裡的按鈕和網址列上下留白一樣了，不會再偏上半個點。
- 分割顯示裡用 http 開啟的網頁，頂欄網址列也會顯示「不安全」的標記了，和側邊欄一樣。
- 分割顯示裡開啟的本地檔案，頂欄網址列顯示檔名了，不再只顯示「file:」；「瀏覽記錄」和「設定」網頁也顯示名字。
- 側邊欄裡資料夾和標籤組的名字現在用空間自己的文字顏色了，和下面的固定網頁、分頁一樣，不再是純黑或純白。
- 在側邊欄裡重新命名分頁、資料夾或標籤組時，輸入的名字保持行原來的文字顏色，不會突然變成純黑或純白。
- 分割顯示時，「已複製連結」這類提示會出現在網頁頂欄下面，不再擋住頂欄上的按鈕，和搜尋列一樣。
- 在側邊欄裡開始重新命名分頁、資料夾或標籤組時，名字停在原來的位置，不會往下掉半個點。
- 側邊欄頂部的空間名字現在和下面的圖示、「分頁」標題左邊對齊。以前普通大小的名字偏右一個點，大字號的偏右半個點。
- 側邊欄裡的「分頁」標題現在和圖示左邊對齊，不再偏右半個點。
- 指令列裡「搜尋 Wikipedia」這類提示旁邊的 Tab 鍵，現在和下面選中結果的回車鍵右邊對齊了，不會再往裡縮 2 個點。
- 速覽開啟本地檔案時，頂欄會顯示檔名了，和側邊欄一樣，不再在圖示旁邊空著。
- 確認框和表單裡的說明文字現在和標題左邊對齊了，不會再往裡縮 2 個點。
- 「新功能」裡的 App 圖示現在和下面的標題、清單左邊對齊了，不會再往裡縮 5 個點。
- 帶圖示的提示（例如縮放比例）現在文字右邊的留白和圖示左邊一樣了，不會再右邊多出 3 個點。
- 用閱讀器看本地檔案時，頂部和結尾的「在…上閱讀原文」會顯示檔名了，不再空著。
- 歡迎視窗裡二選一的步驟，沒選的那個答案會一直帶著描邊。以前按鈕一重繪描邊就沒了，「顯示廣告」「以後」看起來像普通文字。
- 歡迎視窗的「跳過」和上面的進度圓點在同一條線上了，以前低了 3 個點。
- 歡迎視窗的「上一步」和上面卡片的左邊對齊了，就像「繼續」和右邊對齊一樣，以前往裡縮了 3 個點。
- 歡迎視窗「固定常用網站」這一步，每個網站的圖示和名字在方塊裡上下居中了，選中後的底色上下留白一樣。以前離上邊 4 個點、離下邊 11 個點。
- 歡迎視窗的匯入步驟裡，滑鼠移到瀏覽器那一行時的底色每一行都是圓角了，和清單的外框一樣；「保持網站登入」也用同樣的圓角。以前只有第一行的上邊是圓的（被外框裁出來的），其他行都是直角。
- 設定左側欄裡「翻譯」的圖示和其他圖示一樣大了。以前它寬了一半，23 個點，其他的大約 16 個點。
- 匯入視窗裡，一個瀏覽器的數量那行字折成兩行時（例如帶延伸功能的 Chrome），這一行會跟著變高。以前第二行字會跑出這一行，壓在選中底色的邊上。

## [0.9.2] - 2026-11-18

網站可以一律在你選的空間中開啟；「隱藏元素」和「編輯樣式」可以藏起網站的一部分或改它的樣子；封存有了自己的清單；下載規則能把連結和檔案交給其他 App；視窗可以分享分頁；可以給單一網站關掉 JavaScript；「瀏覽記錄」選單更像 Safari；高重新整理率螢幕上捲動更流暢。

### 新功能
- 下載規則：在「設定 › 下載」裡，可以按網址符合，把下載或連結交給其他 App、腳本或 aria2、Motrix、yt-dlp 這樣的下載工具。「新增規則」會先列出現成的規則，「App」一欄會列出你的應用，腳本也可以統一放在一個「Scripts」資料夾裡。設定裡每條規則都讀起來像一句話，例如「以 .torrent 結尾的檔案交給 aria2」，拖移就能調整順序。規則第一次交出去時會先問你，可以選僅此一次、在此網站上一律，或這條規則一律如此，「設定 › 下載」會列出每條規則記住的選取。「開啟網址」規則裡的網址也可以直接在 Zigzag 裡開啟（目前分頁、新分頁或 Zigzag Mini），不再只能交給預設瀏覽器。交出去之前 Zigzag 會先問你，沒有規則符合的照常儲存。詳見 [docs/download-rules.md](https://github.com/ZigaoWang/zigzag/blob/main/docs/download-rules.md)。感謝 [Lakeland97](https://github.com/Lakeland97)。([#191](https://github.com/ZigaoWang/zigzag/issues/191))
- 在分頁下方的空白處按兩下會新增分頁，和 Arc 一樣。側邊欄頂部仍然像標題列一樣，可以在「設定 › 外觀 › 按兩下側邊欄新增分頁」裡關掉。([#262](https://github.com/ZigaoWang/zigzag/issues/262))
- 「讓全螢幕影片填滿」設為「網頁」時，填滿網頁的影片在指標移動時會在右上角顯示一個按鈕，點一下就進入真正的全螢幕。感謝 [Lakeland97](https://github.com/Lakeland97)。([#257](https://github.com/ZigaoWang/zigzag/issues/257))
- 把分頁拖到側邊欄裡分割顯示那一行上，就能加成第三、第四個網頁，就像把一個分頁拖到另一個上面會分割顯示一樣。它會佔你放下那一側的四分之一，四個就是田字格。⌘Z 可以復原。
- 側邊欄底部現在會給每個在背景放聲音的分頁都顯示一張「正在播放」卡片，最多三張，不再只顯示一個，好幾個一起響的時候可以一個個暫停或靜音。新的卡片放在最上面，其他的不會挪位置。感謝 [Lakeland97](https://github.com/Lakeland97)。([#274](https://github.com/ZigaoWang/zigzag/issues/274))
- 「設定 › 外觀 › 網頁縮放」可以設定所有網站預設的縮放比例，和 Chrome、Safari 一樣。用 ⌘+ 或 ⌘− 縮放過的網站會保留自己的縮放，「實際大小」會回到預設值。感謝 [Lakeland97](https://github.com/Lakeland97)。([#273](https://github.com/ZigaoWang/zigzag/issues/273))
- 隱藏側邊欄時，用 ⌘ 點一下、中鍵點一下或「在新分頁中開啟連結」在背景開啟的連結，會在側邊欄那一側短暫顯示一條提示，帶著新分頁的圖示和標題。點一下就切到那個分頁。感謝 [Lakeland97](https://github.com/Lakeland97)。([#272](https://github.com/ZigaoWang/zigzag/issues/272))
- 「瀏覽記錄」選單更像 Safari 了：「最近關閉」裡列出最近關掉的分頁和視窗，可以挑一個重新開啟；下面是今天存取過的網頁，再往下是過去七天每天一個子選單。點網頁會在目前分頁開啟，按住 ⌘ 點會在新分頁開啟。感謝 [Lakeland97](https://github.com/Lakeland97)。([#271](https://github.com/ZigaoWang/zigzag/issues/271))
- ⌘T 的指令列可以拖到視窗裡任何地方，側邊欄上面也行：按住它的邊緣或文字周圍的空白拖移就好，和 Raycast 一樣，放下後會一直待在那裡。拖移時會出現參考線，標出它預設的位置，也就是視窗正中和平常的高度，靠近時會吸附上去，想放回去很容易。按兩下它的邊緣就能回到預設位置。感謝 [miateo](https://github.com/miateo)。([#280](https://github.com/ZigaoWang/zigzag/issues/280))
- 開啟「防止 WebRTC 洩漏 IP 位址」後，像 Google Meet 這樣一開啟就要用 WebRTC 的網站，不會再一聲不吭地打不開：網頁上方會提示此網站嘗試使用 WebRTC，但你已將其阻擋，點「為此網站允許」就會允許它並重新載入網頁。每個網頁只提示一次，網頁裡嵌的框架不會提示，關掉之後這次開啟 Zigzag 期間也不會再提示。感謝 [bkonia](https://github.com/bkonia) 和 [Lakeland97](https://github.com/Lakeland97)。([#276](https://github.com/ZigaoWang/zigzag/issues/276))
- 「設定 › 下載」可以把某種類型的檔案存到它自己的資料夾，或者存好後用 Mac 上的 App 開啟，例如用「預覽」開啟 PDF。「開啟」只對安全的類型有效：App、腳本、安裝程式、壓縮檔、磁碟映像、網頁和指向別處的連結都只會儲存。感謝 [Lakeland97](https://github.com/Lakeland97)。([#263](https://github.com/ZigaoWang/zigzag/issues/263))
- 開啟「設定 › 外觀 › 網址列放在網頁上方」後，地址變成和分割顯示網頁一樣的安靜小框：網站名居中在網頁上方，點一下或按 ⌘L 就在原地展開。後退、前進和重新整理還在左邊，閱讀器、固定的延伸功能和「網站設定」在右邊。感謝 [Lakeland97](https://github.com/Lakeland97)。([#275](https://github.com/ZigaoWang/zigzag/issues/275))
- 「設定 › 分頁 › 視窗分享空間的分頁」開啟後，同一空間的每個視窗會列出相同的分頁，和 Arc 一樣，不再各有各的分頁。每個視窗仍然顯示自己的那一個；一個網頁同一時間只能顯示在一個視窗中，選中在另一個視窗裡開啟著的分頁時會出現「在此顯示」，點一下就把它原樣帶過來，不用重新載入。開啟、關閉、移動、巢狀、群組和分割顯示分頁，每個視窗都會同步；關閉一個視窗不會關掉任何分頁。隱私視窗仍然只有自己的分頁。開啟這個設定會把各視窗的分頁合在一起，關掉則讓每個視窗留下它手上的分頁，兩種情況都不會丟分頁。預設關閉。感謝 [miateo](https://github.com/miateo)。([#162](https://github.com/ZigaoWang/zigzag/issues/162))
- 網站的所有請求，例如相機、麥克風、位置、通知、開啟 App、分享螢幕和彈出式視窗在哪開啟，現在都用網頁上方的同一張卡片，可以選「僅此一次」或「在此網站上一律允許」。拒絕也會像允許一樣被記住，拒絕過的網站不會再一直問。彈出式視窗會問是在目前分頁、新分頁還是 Zigzag Mini 裡開啟，並記住你的選取。有請求在等的網站，分頁上會有一個小點；「網站設定」會列出網站問過的所有權限，可以選詢問、允許或阻擋。感謝 [Lakeland97](https://github.com/Lakeland97)。([#253](https://github.com/ZigaoWang/zigzag/pull/253))
- 可以給所有網站或者單一網站關掉 JavaScript，和 Chrome 一樣。「設定 › 隱私 › JavaScript」管所有網站，選「允許」或「不允許」；網站控制裡的「JavaScript」一行能給目前網站單獨設定，改了會重新載入網頁。關掉的網站在那一行會寫明，網頁看起來壞了也好找原因。Zigzag 自己的網頁和功能照常能用，私密瀏覽視窗裡的選取只對那個分頁有效，「設定 › 隱私 › 網站」裡會列出每個網站的選取，可以忘掉。感謝 [Lakeland97](https://github.com/Lakeland97)。([#282](https://github.com/ZigaoWang/zigzag/issues/282))
- 「設定 › 隱私 › 下載檔案前先詢問網站」（預設關閉）開啟後，網站第一次下載會先問你，和 Safari 一樣。可以對這個網站一直允許，「網站設定」裡也有「下載」一行，可以選詢問、允許或阻擋。感謝 [Lakeland97](https://github.com/Lakeland97)。([#256](https://github.com/ZigaoWang/zigzag/pull/256))
- 在 Zigzag Mini、已安裝的網頁 App，或隱藏了側邊欄的視窗裡，網站有請求在等你時，視窗邊緣會出現一條柔和的線，點一下就能把視窗帶到前面來回答。感謝 [Lakeland97](https://github.com/Lakeland97)。([#284](https://github.com/ZigaoWang/zigzag/pull/284))
- 網站可以一律在你選的空間中開啟，就像 Arc 的 Air Traffic Control。在網站設定裡設好「開啟於」，或在「設定 › 空間 › 在空間中開啟的網站」裡新增網站，之後指向這個網站及其子網域的連結，無論來自其他 App、指令列、網址列還是其他空間裡的連結，都會在那裡新開一個分頁，並有一條小提示告訴你去了哪裡。空間用的是自己的個人資料時，網站的 Cookie 也是分開的，就像 Firefox 的容器分頁。重定向、登入和網頁自己的彈出式視窗都會留在原處，私密瀏覽視窗不受影響，Zigzag Mini 也一樣，直到你把它的網頁移到 Zigzag 裡。空間被移除後，它的網站會重新在任何空間中開啟。感謝 [retorquere](https://github.com/retorquere)。([#286](https://github.com/ZigaoWang/zigzag/issues/286))
- 「設定 › 空間 › 新空間使用自己的個人資料」預設關閉，開啟後新增的空間會自帶一份個人資料，有自己的登入狀態、延伸功能和瀏覽記錄，不用每次手動新增。個人資料以空間命名，你給空間起名時會跟著改，沒有其他個人資料用這個顏色時也會用空間的顏色。空間編輯器裡仍然可以選別的個人資料，已有的空間、匯入的空間和私密瀏覽視窗都不受影響。感謝 [pyoio](https://github.com/pyoio)。([#291](https://github.com/ZigaoWang/zigzag/issues/291))
- 沒有開啟網頁的空間不再是純白或純黑，而是鋪上一層很淡的空間顏色，像是側邊欄的淺色版。空間編輯器裡新增了「背景」一行：點一下「選取影像…」可以在字標後面放一張你自己的影像，點一下「移除」就去掉。Zigzag 會儲存一份按你的螢幕大小縮好的副本，所以就算原圖被移走或刪掉，影像也還在。私密瀏覽視窗保持原樣。
- 「設定 › 密碼 › 密碼管理器」可以選取由誰儲存和填寫密碼：Zigzag，或 Apple 的 iCloud 密碼延伸功能。選取 iCloud 密碼會照常彈出確認後新增這個延伸功能，把它的按鈕固定在網址列旁，並在這份個人資料裡關掉 Zigzag 自己的儲存和填寫，兩邊不會同時彈出提示。點一下延伸功能的按鈕，輸入 macOS 顯示的驗證碼就能連線。改回 Zigzag 後，儲存和填寫會恢復成原來的樣子，延伸功能會留著，不需要的話可以在「設定 › 延伸功能」裡移除。自己從 Chrome 線上應用程式商店新增這個延伸功能時，也會問一次要不要切換。「密碼」視窗兩種情況下都能用。感謝 [bkonia](https://github.com/bkonia)。([#248](https://github.com/ZigaoWang/zigzag/issues/248))
- 網站要求提供憑證來確認你的身分時（有些單位的 Outlook、Microsoft 登入和內網就是這樣），Zigzag 會像 Safari 一樣從你的鑰匙圈裡提供憑證。網頁上會出現一個面板，列出網站能接受的憑證，寫明每個是誰頒發的、什麼時候過期，還有「一律為此網站使用這個憑證」，預設開啟，下次就不用再選了。「設定 › 隱私 › 網站」會列出每個網站用的憑證，可以忘掉。憑證刪掉或過期後會重新詢問，點「取消」就不帶憑證繼續；私密瀏覽視窗每次都會問，選取只保留到視窗關閉。要新增憑證，在「鑰匙圈存取」裡開啟它的 .p12 檔案就行；macOS 可能會問一次是否允許 Zigzag 使用它的金鑰。感謝 [ldhieu](https://github.com/ldhieu)。([#297](https://github.com/ZigaoWang/zigzag/issues/297))
- 在側邊欄裡點一下之後，按 ⌘A 會選中「分頁」部分的所有分頁，和 Arc、Finder 一樣，可以一起關閉、移動、固定或分割顯示。收起的群組裡和摺疊起來的分頁下面的分頁不會被選中，按 Esc 取消選取。在網頁、網址列或重新命名框裡按 ⌘A，還是選中那裡的文字。感謝 [Kevoin](https://github.com/Kevoin)。([#302](https://github.com/ZigaoWang/zigzag/issues/302))
- 封存的分頁有了自己的清單，就像 Arc 的封存。在「瀏覽記錄 › 顯示封存」或指令列裡的「顯示封存」開啟它：自動收起的分頁按封存的日期排好，每個都寫著網站和它原來所在的空間。點一下一個就會在那個空間裡重新開啟。清單可以搜尋，也可以「清除封存」，之後用提示裡的「復原」可以恢復。「設定 › 分頁 › 封存閒置的分頁」關著時，清單會說明這一點，並給出開啟它的按鈕。私密瀏覽視窗的分頁永遠不會封存。
- 分頁、固定分頁和收藏可以用你自己的影像當圖示。在它的選單裡點「變更圖示…」，下方的「選取影像…」可以選 1 MB 以內的 SVG、PNG、JPEG、HEIC、PDF 或 ICNS 檔案，「使用網站圖示」會換回網站自己的圖示。Zigzag 會存一份自己的副本，原檔案移走或刪掉圖示也還在；SVG 會安全地繪製，不執行腳本，也不從別處載入任何東西。感謝 [bkonia](https://github.com/bkonia)。([#303](https://github.com/ZigaoWang/zigzag/issues/303))
- 「複製連結」會去掉 utm_source 這類追蹤引數，貼上到支援富文字的地方時會是帶網頁標題的連結。
- 新增「隱藏元素」，類似 Arc 的 Boosts，可以把網站上你不想看到的部分藏起來。在「網站設定」的 ⋯ 選單裡選它，把指標移到橫幅、側欄或彈出式視窗上點一下，它就不見了，以後每次開啟這個網站也不會再出現。完成後按 Esc。「網站設定」會顯示隱藏了幾個，點「全部還原」就能找回來，在「設定 › 隱私 › 網站」裡也能忘掉。在私密瀏覽視窗裡隱藏的，只保留到視窗關閉。
- 「網站設定」的 ⋯ 選單裡新增「編輯樣式…」，可以給網站寫你自己的 CSS，類似 Arc 的 Boost：邊輸入網頁邊變，以後每次開啟都在。留空就是關閉。只能寫普通 CSS，不能匯入其他樣式表，也不能有腳本或網址，所以貼上來的樣式不會載入或傳送任何東西。網站有自訂樣式時，「網站設定」會多一行「自訂樣式」，「設定 › 隱私 › 網站」裡會標成「已自訂樣式」，可以忘掉；私密瀏覽視窗裡的樣式只保留到視窗關閉。

### 修正
- 在 macOS 15 上，Bitwarden 能用了，不會再一開啟就說不支援 WebAssembly。macOS 15 自帶的 WebKit 會忽略延伸功能執行 WebAssembly 的許可，Bitwarden 的密碼庫程式碼離不開它，於是被拒絕了。現在 Zigzag 會用這個 WebKit 認得的寫法給這類延伸功能這個許可，腳本能從哪裡載入的限制不變。macOS 26 及以後的版本不受影響。感謝 [ldhieu](https://github.com/ldhieu)。([#298](https://github.com/ZigaoWang/zigzag/issues/298))
- 高重新整理率螢幕上捲動和動畫更流暢了。網頁現在按螢幕的完整重新整理率繪製，在 ProMotion 螢幕上每秒最多 120 次，和 Chrome 一樣，不再最多 60 次；以前網站自己的平滑捲動、動畫和隨捲動移動的內容看起來會一頓一頓的。想換回原來的重新整理率，可以在「設定 › 開發者 › 功能旗標」裡開啟 Prefer Page Rendering Updates near 60fps。
- 頂部有一條深色導航欄的淺色網站（例如 star-history.com），在深色網頁關閉或沒有生效時，不再顯示成一半深色：深灰色的字壓在深色背景上，輸入欄位和圖表卻是白的。Zigzag 之前把這條深色欄當成了整個網頁是深色的，之後每次都在深色背景上載入這個網站，所以把網站的「深色網頁」一行設為「關」也沒用。已經被當成深色的網站，下次開啟時就會恢復正常。
- 在「編輯 › 拼寫和語法」或文字框的右鍵選單裡關掉「自動糾正拼寫」後，所有網頁、視窗都會記住，重新開啟 Zigzag 也一樣，和 Safari 一樣，不再只對關掉它的那個網頁有效。「輸入時檢查拼寫」「檢查拼寫和語法」和「編輯 › 替換」裡的選項也是如此。在你選取之前，網頁會跟隨 Mac 的設定糾正拼寫，也就是「系統設定 › 鍵盤 › 文字輸入」裡的設定。感謝 [abclint](https://github.com/abclint)。([#296](https://github.com/ZigaoWang/zigzag/issues/296))
- 側邊欄裡分割顯示的那一行像分頁一樣顯示每個網頁的標題：每個網頁各佔一樣寬的一段，帶圖示和標題，中間用細線隔開。關閉按鈕和分頁一樣，滑鼠指上去才出現；在目前的分割顯示裡，你正在用的那個網頁標題顏色更深。側邊欄太窄放不下標題時，每個網頁只顯示圖示。
- 從 Arc 匯入時，收藏會留在所顯示空間所屬的個人資料中，不再混入從其他 Mac 同步來的收藏或舊清單。每份個人資料裡的同一網頁只會新增一次。感謝 [adagradschool](https://github.com/adagradschool)。([#290](https://github.com/ZigaoWang/zigzag/pull/290))
- 全螢幕時，顯示側邊欄並開啟「無邊框網頁」的情況下，網頁碰到螢幕邊緣的角現在是直角，不再是圓角、在右上角和右下角露出一小塊側邊欄顏色的三角，沒有開啟網頁或網頁載入時最明顯。在視窗裡，網頁的圓角跟著視窗本身的圓角走，不管 macOS 把視窗畫得多圓。感謝 [alextend](https://github.com/alextend)。([#283](https://github.com/ZigaoWang/zigzag/issues/283))
- HLTV（hltv.org）不再顯示博彩廣告：網頁兩側的廣告欄、點一下就會開啟博彩網站的背景圖，以及標誌旁邊和側欄裡的橫幅和賠率框都去掉了。新聞、比賽、比分和影片照常。感謝 [alextend](https://github.com/alextend)。([#283](https://github.com/ZigaoWang/zigzag/issues/283))
- 全螢幕時，跟著選單列一起出現的關閉、最小化和全螢幕按鈕後面又有了一條欄，隱藏側邊欄時不會再直接浮在網頁上。
- 輸入網址時不帶 http:// 或 https://，例如開發伺服器用的 localtest.me:3000，如果網站無法透過安全連線存取，就會改用 http 開啟，和 Chrome、Safari、Firefox 一樣。Zigzag 仍然先試 https，只有安全連線完全沒有回應時才改用 http：遇到憑證警告不會繞過，要求只能透過安全連線存取的網站也不會。貼上、拖到網址列或從選中的文字開啟的網址也是這樣。([#252](https://github.com/ZigaoWang/zigzag/issues/252))
- 安全加固：網站作為下載傳送的網頁一定會被儲存，不會當成它的網頁顯示；延伸功能只能替換它自己下載的檔案，被替換的檔案會移到垃圾桶；網頁重新載入時被重定向到別處，網址列仍然顯示你正在看的網頁；為某個網站存下的使用者名稱和密碼只會在這個網站自己的網頁上傳送，不會發給嵌在網頁裡的其他網站內容；來自 Chrome 應用商店的延伸功能只有經過商店本身簽名才會安裝，和 Chrome 一樣；延伸功能自己的監聽器不會收到它的使用者腳本發出的訊息；按下「停止」後，AI App 的操作不會再生效；複製的密碼和金鑰不會進入剪貼簿歷史，Zigzag 結束時會被清除；鎖定螢幕時「密碼」會鎖上；網站規則只允許短 PIN 時，不會給它「強密碼」；網頁截圖和分頁歷史只有你自己能讀取；每個 PDF 都在它自己的沙盒輔助程序裡開啟。
- 在每個網頁上不停重新連線自己的延伸功能（例如兩個 Sound Booster 延伸功能）不再讓 Zigzag 一直忙碌。這樣持續幾秒後，Zigzag 只讓它在那個網頁上隔一段時間才試一次，在延伸功能日誌裡記一次，並說出是哪個延伸功能，用「關閉…」可以只在那個網站上關閉它，或者在所有網站上關閉它。其他延伸功能，以及這個延伸功能在其他網頁上，都不受影響。
- 小播放器會跟著短影片連播走，例如抖音：下一個影片開始播放時會切過去，不再顯示黑屏。感謝 [alextend](https://github.com/alextend)。([#267](https://github.com/ZigaoWang/zigzag/issues/267))
- 從 Arc 匯入會保留 Arc 的個人資料。你的 Arc 空間分佈在多份個人資料裡時，Arc 裡自己建的每份個人資料都會變成同名的 Zigzag 個人資料（已有同名的就放進那份），連同它的空間、收藏、瀏覽記錄和登入狀態；Arc 預設個人資料裡的空間會放進你匯入到的那份個人資料。再次匯入不會重複新增，只用一份 Arc 個人資料時和以前一樣。感謝 [miateo](https://github.com/miateo)。([#279](https://github.com/ZigaoWang/zigzag/issues/279))
- Proton Pass 能用了：它的視窗不再說瀏覽器在啟用它時遇到困難、讓你更新瀏覽器，而是直接開啟登入頁。它啟動後會把自己的延伸功能介面藏起來不讓別的腳本用，在 Zigzag 裡這樣做會讓它收不到自己的訊息。感謝 [JonasNowak](https://github.com/JonasNowak)。([#287](https://github.com/ZigaoWang/zigzag/issues/287))
- 匯入視窗裡選了 Chrome 後，「匯入」按鈕不再跑到視窗底下點不到。螢幕放得下時，視窗會跟著你選的內容變高；放不下時，瀏覽器清單和選項可以捲動，「匯入」和「以後」一直留在底部。感謝 [tachebleue](https://github.com/tachebleue)。([#293](https://github.com/ZigaoWang/zigzag/issues/293))
- 網站的請求卡片（相機、位置、通知、彈出式視窗等）現在會跟著下面的網頁變成淺色或深色，和網頁上方的欄一樣，「僅此一次」的選單也一樣。以前在淺色的空間裡，網站是深色的或者 Mac 開著深色模式，它還是淺色的。卡片顯示時網頁變了，它也會跟著變。感謝 [Lakeland97](https://github.com/Lakeland97)。([#300](https://github.com/ZigaoWang/zigzag/issues/300))
- 背景的分頁正要進入睡眠或被關掉時，如果它的網站剛好把它轉到另一個網站，Zigzag 不會再意外結束了，之前就有一次是在 Mac 喚醒後一兩分鐘發生的。網頁還在載入的分頁現在會等它載入完再睡眠，Zigzag 不再需要的網頁也會稍等一下再關掉，不再和 WebKit 撞在一起。感謝 [rcoopr](https://github.com/rcoopr)。([#305](https://github.com/ZigaoWang/zigzag/issues/305))
- 更新現在只在一個地方顯示：側邊欄底部的卡片。「檢查更新…」之後，卡片會顯示下載進度和已下載多少，接著是準備更新，準備好後出現「重新啟動」，不再同時彈出提示和卡片說同一件事。卡片會顯示完整的版本號；側邊欄隱藏時，它會出現在視窗的同一個角落。
- 選取登入框下方 iCloud 密碼的「啟用密碼自動填寫」，現在會和點它的按鈕一樣開啟輸入驗證碼的地方，不再沒有反應。感謝 [bkonia](https://github.com/bkonia)。([#248](https://github.com/ZigaoWang/zigzag/issues/248))
- Mac App 可裝可不裝的延伸功能（例如 Better Passwords）不裝 App 也能正常用了：不再顯示「Invalid call to runtime.connectNative()」，Zigzag 也不再提示它需要配套的 App。感謝 [bkonia](https://github.com/bkonia)。([#248](https://github.com/ZigaoWang/zigzag/issues/248))

## [0.9.1] - 2026-11-16

新增防止 WebRTC 洩漏 IP 位址；「清除」更聰明，分割顯示當作整體，按之前就能看到會關閉哪些；收藏會顯示自己的狀態，空間名稱捲動時留在頂部；大量安全加固；全應用的文字和控制元件都對齊到像素。

### 新功能
- 「設定 › 隱私」裡新增「防止 WebRTC 洩漏 IP 位址」：使用代理或 VPN 時，網站無法再透過 WebRTC 得知你的真實 IP 位址。開啟後，除了你允許的網站，其他網站都不能用 WebRTC：每個網站的「網站設定 › 權限」裡都有 WebRTC 一行，沒有 WebRTC 的網站發起通話時會詢問是否「允許並重新載入」。允許之後，Meet、Zoom、Teams 和 Discord 的通話都能正常使用。預設關閉；私密瀏覽視窗也遵循這個設定，但不會記住你在其中允許的網站。([#229](https://github.com/ZigaoWang/zigzag/issues/229))
- 選中一段是網址但不是連結的文字（例如帖子裡的 example.com）後右鍵點一下，會有「開啟」和「在新分頁中開啟」，和 Chrome 的「轉到」一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#234](https://github.com/ZigaoWang/zigzag/issues/234))
- 開發者工具的 ⋯ 選單、「顯示 › 開發者」和指令列裡新增「停用影像」和「停用樣式」，可以看看處於開發者模式的網頁在沒有圖片或沒有 CSS 時是什麼樣。和其他選取一樣，它們只對那個分頁有效，只是網頁開啟的分頁會和它共用「停用影像」：在任何一個裡開啟或關閉，兩個都會跟著變，⋯ 選單裡也都顯示出來。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- 在「設定 › 分頁」裡開啟「離開 Zigzag 時顯示小播放器」後，正在看影片時切到別的 App 或別的桌面（停留一小會兒以上），影片會在 Zigzag 的小播放器裡繼續播放，浮在其他 App 上面。回到它的分頁，影片就回到網頁裡；回到別的分頁，它會繼續播放，直到你回到它的分頁。靜音或暫停的影片、你自己開啟的子母畫面都不受影響。預設關閉。感謝 [alextend](https://github.com/alextend)。([#238](https://github.com/ZigaoWang/zigzag/issues/238))
- 分頁群組：選中幾個分頁（⌘ 點一下或 ⇧ 點一下它們那一行），選「將分頁分組」，或者在一個分頁上選「用分頁新增群組」，它們就會變成側邊欄「分頁」部分裡的一個資料夾，和固定分頁的資料夾一樣。點一下就能展開或收起，從它的選單裡重新命名，它的分頁會一直待在一起：把分頁拖到它上面或它的分頁之間就放進去，拖出來就移出，也可以把整個群組拖到別處。它的選單裡還有「取消群組」「移到空間」和「關閉群組」，「關閉群組」會關掉裡面的分頁，可以復原。重新開啟 Zigzag 後群組還在，「清理」會把一個群組當作一個整體保留或關閉，群組裡也能用分割顯示，分頁都沒了的群組會自動消失。感謝 [Lakeland97](https://github.com/Lakeland97)。([#209](https://github.com/ZigaoWang/zigzag/issues/209))
- 新分頁進入側邊欄的方式和關閉的分頁離開時一樣：下面的分頁往下滑出空位，新的一行一邊展開一邊淡入，不管是用鍵盤、滑鼠還是連結開啟的都一樣。移進來的分頁、展開的資料夾和群組也是這樣。開啟「減少動態效果」時只淡入。
- 網址列放在網頁上方時，會顯示完整網址：網站名稱是深色，其餘部分是灰色，因為那裡放得下；彈出式視窗和 Zigzag Mini 寬度夠時也一樣。側邊欄裡的地址仍然只顯示網站名稱。網址太長時先截掉路徑的結尾，網站名稱不會被截斷。
- 相機和麥克風在「網站設定」裡成了兩個單獨的權限：網站會分別詢問，一個問完再問另一個（第一個點了不允許，或者其中一個已經被阻擋，就不會再問另一個），要同時用兩個的通話只有兩個都允許時才能開始。之前兩個都允許過的網站會保留。([#243](https://github.com/ZigaoWang/zigzag/issues/243))
- 「在網頁中尋找」（⌘F）會一次標出網頁上所有符合的結果，用淺黃色（深色網頁上是琥珀色），目前那一個用更醒目的橙色。網頁右邊緣的捲軸位置會為每個符合的結果畫一條刻度，一眼就能看到它們都在哪裡，點一下刻度就跳到那個符合的結果。網頁變化時標記會跟著更新，關閉搜尋列後就會消失。感謝 [Lakeland97](https://github.com/Lakeland97)。([#244](https://github.com/ZigaoWang/zigzag/issues/244))
- 其他 App 或腳本開啟的連結第一次以新分頁開啟時，Zigzag 會問一次要不要改為在 Zigzag Mini 中開啟這類連結。點「使用 Zigzag Mini」就會開啟這個設定，並把這個網頁移到 Zigzag Mini 視窗裡；「設定 › Zigzag Mini」裡也能隨時開關。([#246](https://github.com/ZigaoWang/zigzag/issues/246))
- Zigzag Mini 裡也能用「在網頁中尋找」（⌘F），搜尋列和標記都和瀏覽器視窗裡一樣。([#246](https://github.com/ZigaoWang/zigzag/issues/246))
- Zigzag Mini 會按你上次調整的大小開啟。([#246](https://github.com/ZigaoWang/zigzag/issues/246))
- 更新下載好後，每個視窗的側邊欄底部都會顯示「更新已就緒」和版本號，點「重新啟動」就會更新，視窗和分頁都原樣回來。關掉它的話，更新會像以前一樣在結束 Zigzag 時安裝；這期間「Zigzag › 檢查更新…」會變成「重新啟動以更新」，「設定 › 通用」裡也會顯示新版本已可安裝。Zigzag 現在每隔幾小時、以及 Mac 喚醒後都會悄悄檢查更新；等待安裝期間如果又出了更新的版本，會換成更新的那個。「檢查更新…」的結果改用提示條顯示，不再彈出式視窗。

### 修正
- Zigzag 各處的文字都在按鈕、輸入欄位和各行裡按大寫字母精確居中，旁邊的圖示對齊，間距均勻：側邊欄、面板、提示、通知、「設定」、「瀏覽記錄」和其他視窗都是。之前有些地方會偏低最多一個點。
- 側邊欄裡分頁上方的「清除」會把分割顯示當作一個整體：只要最近用過其中任何一個網頁就保留，要關就一起關，不會只留下一半；有網頁在播放或帶著固定分頁的分割顯示也會保留。巢狀著其他分頁的分頁會和它們一起保留或關閉，摺疊起來的也一樣。幾分鐘前才離開的分頁，不再算作「有一陣子沒用」。
- 指標移到「清除」上，或用 Tab 鍵移到它上面時，它要關閉的分頁會變暗，並直接說明要做什麼，例如「關閉 3 個有一陣子沒用的分頁」或「關閉最後 2 個分頁，空間將變為空」。每點一次，關掉的分頁一消失，就會顯示下一次要關閉哪些。分割顯示的那一行會整行一起變暗，隨時間淡出時也按其中最近用過的網頁來算。
- 在使用瀏覽器自帶影片控制元件的網站上，小播放器裡暫停的影片不會再把網頁自己的控制元件疊在卡片的控制元件上。([#230](https://github.com/ZigaoWang/zigzag/issues/230))
- 網站還沒有請求過任何權限時，「網站設定」的「權限」頁會說明這一點，不再是空白一頁；沒有可重設的內容時也不再顯示「重設權限」。([#232](https://github.com/ZigaoWang/zigzag/issues/232))
- 網頁還在載入時點一下「閱讀器」，會等網頁載入完成後再開啟，不再在空白網頁上提示沒有文章。再點一下一次可以取消。([#233](https://github.com/ZigaoWang/zigzag/issues/233))
- 翻譯中文維基百科的網頁時，會按簡體中文翻譯一次，翻譯完成後提示已翻譯。網頁上的繁體中文文字（例如語言變體選單）不再觸發第二次翻譯、彈出 macOS 的「下載語言以翻譯」視窗，這個網站接下來的繁體網頁也不會。現在只有在你要翻譯的網頁語言還沒有下載到 Mac 上時，才會出現下載視窗。([#231](https://github.com/ZigaoWang/zigzag/issues/231))
- Apple Store 結帳頁面的付款方式裡只顯示一個 Apple Pay 標誌，不再把 Apple Pay 標誌和 Apple 標誌加「Pay」文字疊在一起。([#235](https://github.com/ZigaoWang/zigzag/issues/235))
- 加強了網頁、彈出式視窗、連結、下載、地址顯示和安全連線方面的安全性。
- 捲動側邊欄時，空間名稱會一直留在頂部，和 Arc 一樣；清單捲動時名稱下方有一條細線，下面的行從名稱下面經過，不會透出來。
- 收藏會顯示哪些已經開啟，和分頁一樣：已開啟的收藏是更亮的方塊，帶一圈細邊，沒開啟的保持原樣，圖示一律保持原色；目前所在的那個是選中分頁的卡片樣式。
- 收藏離開了原來的網頁時會顯示出來，和固定分頁的「原網頁 / 目前網頁」一樣：方塊上顯示目前網頁的圖示，角上是收藏自己的小圖示；指標移上去會同時顯示兩個名稱，右鍵選單裡的「回到收藏的網頁」可以回去，分割顯示收藏也一樣。
- 指標移到分頁或固定分頁上、出現關閉或返回按鈕時，標題不再移動或被截得更短：按鈕顯示在標題淡出的末尾上。
- 在 Zigzag Mini 裡點「在…中開啟」，網頁移到一個剛開啟、還顯示著指令列的視窗時，指令列會關閉，不再擋在網頁上。
- 彈出式視窗頂部欄裡的視窗按鈕現在垂直居中，網頁一直鋪到視窗底邊，不再露出一條頂部欄顏色的細邊；不安全的網頁也和網址列一樣用開啟的鎖標出。
- 開啟「防止 WebRTC 洩漏 IP 位址」後，「網站設定」不再把每個網站都算作已阻擋 WebRTC，也不再為此顯示「重設權限」。「權限」裡仍有 WebRTC 一行，可以在通話前先允許；網站還沒請求過任何權限時，這一行上方會照常說明。([#229](https://github.com/ZigaoWang/zigzag/issues/229))
- 在小播放器裡暫停後，側邊欄的「正在播放」卡片會保留，並顯示「播放」，直到影片離開小播放器；暫停時即使指標不在上面，小播放器也會顯示播放按鈕。卡片和小播放器上的播放按鈕現在播放和暫停的方式一致。
- 「正在播放」卡片的長標題現在和側邊欄各行一樣在末尾淡出，不再用省略號截斷；「下載」面板裡的「開啟下載資料夾」也和上面的檔名對齊了。
- 「顯示所有分頁」開啟時，會隨 Zigzag 的其他部分一起切換深色或淺色，不再在白色文字後面保留淺色背景。卡片顯示的也是網頁現在的樣子，而不是切換深淺色之前拍的截圖。
- 空間編輯器顯示跟隨 Mac 的空間時，「明暗」和側邊欄上的顏色一致：白天淺、夜裡深；編輯器開著時切換淺色或深色，它也會跟著變。
- 「設定 › Zigzag Mini」裡，「新增 Zigzag Mini」這一行的高度剛好容下一行說明，按鍵也在行的正中。
- 「瀏覽記錄」網頁上，「清除瀏覽記錄」和下面的時間對齊；一個時段只有一個網站時，不再把頁數顯示兩次。
- 「設定 › 鍵盤快速鍵」裡，「進入全螢幕」會和選單列一樣顯示地球儀鍵加 F，不再只顯示一個 F。
- 簡體中文裡，「外觀」和「隱私」中兩句話之間不再多出一個空格，「開發者模式」的說明也不再把「開啟」拆到兩行。
- 深色模式下，關閉狀態的開關不再幾乎融進網頁，而是像 macOS 的開關一樣，用比網頁更淺的灰色軌道。
- 同一組設定裡的選單寬度一致，上下對齊，例如「外觀」裡的「側邊欄大小」「每行收藏數」和「深色網頁」。
- 沒有更新過時（例如用新的資料資料夾第一次開啟 Zigzag 之後），「通用」裡不再顯示「恢復到上次更新之前」。
- Zigzag 少用了約 9 MB 記憶體：只允許安全連線的網站清單改為在需要顯示憑證警告時直接尋找，不再在啟動時整個讀入。
- VoiceOver 會讀出 Zigzag 自己的按鈕、開關、選單和各行的名稱，例如「後退」「下載」或分頁的標題，也會說出哪個是目前分頁。之前它們被讀成以圖示命名的圖片，有的甚至沒有名稱。
- 「新功能」現在顯示在網頁上，位於網頁上方那一欄的下面，不再壓住地址和開發者工具。
- 從側邊欄開啟的延伸功能彈出式視窗會留在視窗裡，不再伸出視窗左邊。
- 引導裡「沒有找到其他瀏覽器」的提示現在在卡片里居中。
- 「安裝為應用」的名稱輸入欄位在淺色模式下也會顯示可以輸入的狀態，和深色模式一樣。新增延伸功能的面板裡，網站名稱不再在連字元處斷成兩行。
- Mac 使用淺色模式時，在私密瀏覽視窗裡開啟「顯示所有分頁」，不再每次都給在背景載入的每個分頁重新拍一張預覽圖。
- 側邊欄在右側時，從網址列下方開啟的「網站設定」會在調整視窗大小時一直留在網址列下方，不再被視窗邊緣截掉。
- 延伸功能固定在網址列裡的按鈕開啟的彈出式視窗，在網址列移動後改變大小時，也會一直留在按鈕下方。
- 網站的憑證是自己簽名的（例如透過 192.168.1.1 開啟的路由器）時，警告會說明憑證是自簽名的，不再說憑證屬於另一個地址。為某個 IP 位址簽發的憑證，現在也算作屬於這個地址。
- 英文裡兩個句子連在一起時，如果第一句以右引號結尾，中間的空格會保留。
- 從私密瀏覽視窗開啟的彈出式視窗，在開啟它的分頁關閉後，仍然沿用那個分頁裡對 WebRTC 的選取。
- 用舊語言程式碼標註的網頁（例如希伯來語的 iw、印度尼西亞語的 in），會按正確的語言提供翻譯。
- 深色模式下，用空間顏色填充的按鈕（例如網站權限提示裡的「允許」、「新功能」裡的「完成」）現在用深色文字，不再是看不清的白字。
- 翻譯網頁的提示不會再出現在「瀏覽記錄」或「設定」上。
- 網站的權限提示和「要儲存密碼嗎？」會在網頁頂部輪流出現，不再疊在一起；有提示時出現的通知會顯示在它下方。切換分頁時「新功能」會關閉，開啟「安裝為 App」等表單時它也會讓開，不再壓在下面。
- 簡體中文的措辭在「設定」、「網站設定」和歡迎視窗中讀起來更自然。
- 歡迎視窗裡的「日曆」和「雲端硬碟」，以及開發者工具裡的「膝上型電腦」、「桌上型電腦」和「全高畫質」網頁尺寸，現在都用你的語言顯示。
- 顯示錯誤網頁（例如憑證警告）的分頁會顯示警告圖示，不再沿用上一個網頁的圖示。
- 暫時不能用的按鈕（例如空間編輯器裡的「使用預設顏色」），文字依然清楚可讀。
- 「瀏覽記錄」會用 PDF 的檔名來列出它，不再只顯示網站名。
- 網址裡沒有檔名的 PDF（例如下載連結）在分頁和「瀏覽記錄」裡會用網站給它的名稱，網站沒給名稱時用網站名，不再用網址的最後一段。
- 網頁還在載入時設為收藏或固定的分頁（例如正在跳轉到首頁的 en.wikipedia.org），載入完成後不再顯示為離開了原來的網頁。真的離開了原來網頁的收藏，在新網頁的圖示出來之前顯示自己的圖示，不再顯示預留位置圖示。
- 「設定 › 密碼」裡關閉「填寫儲存的密碼」後，或者開著 Bitwarden、1Password 這類密碼管理器延伸功能時，登入輸入欄位裡不再顯示鑰匙圖示，它之前會蓋住延伸功能自己的圖示。([#236](https://github.com/ZigaoWang/zigzag/issues/236))
- 側邊欄底部的空間圖示在每種「側邊欄大小」下都會跟著變，「小」和「中」都比以前大一點；空間很多時圖示也保持這個大小，放不下就左右捲動，不再縮小。感謝 [alextend](https://github.com/alextend)。([#238](https://github.com/ZigaoWang/zigzag/issues/238))
- DeepSeek 不會再讓你檢查瀏覽器外掛了，包括廣告阻擋還沒取得規則清單時就開啟的分頁，以及已安裝廣告阻擋延伸功能的情況。開啟廣告阻擋時，被擋下的遙測請求總會得到一個空回應，什麼都不會發出去。([#208](https://github.com/ZigaoWang/zigzag/issues/208))
- 沒有選中輸入欄位時按刪除鍵，網頁不會再後退了，和 Safari、Chrome 一樣。在側邊欄選中多行時，刪除鍵仍會移除這些行。
- 面板、選單、提示、表單和網頁對話方塊的出現與消失用的是同一套平靜、一致的動畫。網頁對話方塊像其他表單一樣淡入淡出，表單和速覽背後的暗色隨它們一起淡入淡出，分頁預覽和密碼選單從所屬的位置展開，關掉後馬上選取會直接點到下面的內容，並遵循「減少動態效果」。
- 「瀏覽記錄」會在一天的時段變化時另起一個標題，瀏覽了一整天后，晚上的網頁不會再列在「昨天上午」下面。
- Downie 等只在安裝時新增右鍵選單項目的延伸功能，結束並重新開啟 Zigzag 後選單項目還在，和 Chrome 一樣。點一下 Downie 的按鈕會把網頁發給 Downie（會先詢問），不會再開啟延伸功能的設定；詢問來自你所在的網站，所以在那裡選「一律開啟」就不用每次再問。([#239](https://github.com/ZigaoWang/zigzag/issues/239))
- 開啟「防止 WebRTC 洩漏 IP 位址」後，每個網站只會問一次是否允許通話：點「不允許」會存成這個網站的「阻擋」，關掉的詢問在下次開啟 Zigzag 前，任何分頁都不會再問。開關一直在「網站設定」裡。
- 在網頁上輕掃前進或後退時，網頁旁邊露出的是一塊素淨的灰色底，淺色深色都適配，網頁邊緣帶一道柔和的陰影，不再露出一條取自網頁顏色、可能帶著奇怪色塊的邊。圓形箭頭也一直留在網頁卡片裡，不會懸到側邊欄、另一個分割顯示或視窗邊緣外面。
- 1Password 已經能在 Zigzag 裡用時，不會再提示你在 1Password 裡新增 Zigzag。只有 1Password 真的拒絕連線時才會提示，本次連上過一次後就不再出現。
- 切換分頁或網頁載入時，左上角的視窗按鈕會穩穩待在原處，之前綠色的那個會往左上方閃跳一下。
- 腳本或其他 App 開啟 Mac 上儲存的網頁（例如 Python 用 `webbrowser.open("file:///…/plot.html")` 開啟的圖表）時，會在 Zigzag（或 Zigzag Mini）裡開啟，不再沒反應。只限 HTML、SVG 和 PDF 檔案，不會開啟資料夾或其他檔案。
- 翻譯網頁時，夾著英文名稱的中文、日文、俄文等標題或短句（例如標題為「類似 Little Arc 功能」的 GitHub 議題）也會被翻譯，不再因為看起來有點像英文而保持原樣。
- Zigzag Mini 裡的登入頁把你送回開啟它的 App 後，等那個 App 開啟，Zigzag Mini 就會關閉；直接跳到某個 App 的連結也不會再留下一個空的 Zigzag Mini 視窗。([#246](https://github.com/ZigaoWang/zigzag/issues/246))

- 開啟「雙頁」時，只有一頁的 PDF 會居中顯示，不再像書的第一頁那樣單獨靠右。
- 用「使用強密碼」產生的強密碼會一直留在「密碼」裡，直到同一帳號有更新的強密碼取代它，不管網站要多久才確認。還沒確認的強密碼不會再在兩週後被刪除。
- 在沒有表單的網頁上，「用『我的名片』填寫」會填寫你所在輸入欄位周圍的姓名、電子郵件和地址輸入欄位，網頁自己元件裡的輸入欄位也能填寫。網頁上沒有能填寫名片資訊的地方時，會提示你。
- 密碼選單一開啟，就能用方向鍵在各行之間移動，只有 Return 鍵要稍等一下。
- 「從資料夾安裝…」和應用自帶的延伸功能，會在「設定」所在的視窗裡顯示確認視窗，不會出現在別的視窗裡；只開著「設定」時也不再沒有反應。
- 你在網頁上點一下、延伸功能在這個網頁上的腳本把這次點一下傳過去時，延伸功能就能開啟它的側邊面板，和 Chrome 一樣。
- 延伸功能的背景可以連線 Mac 上的應用，或者它的清單裡列出的網站，和 Chrome 一樣。
- 從資料夾安裝的延伸功能，會保留之前連線配套應用的權限。
- AI 應用耗時較長的工具呼叫，不會再因為期間開啟了很多其他連線而被中斷。
- 另一個應用佔用了 AI 應用的埠時，Zigzag 只會在金鑰可能已經給過 AI 應用的情況下才更換金鑰，不再每次啟動都換。
- 你要去的檔案總會下載，哪怕緊接著另一個下載：貼上後重定向到檔案的連結、「5 秒後開始下載」的網頁，或直接開啟檔案的彈出式視窗。網頁自行一個接一個地開始下載仍會被攔下，現在會有提示說明，而不是什麼都不發生。
- 網站請求相機或麥克風時，不再先詢問是否使用 WebRTC 並重新載入網頁：只有網站發起通話時才會詢問 WebRTC。
- 「防止 WebRTC 洩漏 IP 位址」也覆蓋彈出式視窗，每個都按它所在網站的選取；在彈出式視窗裡發起通話時，會在開啟它的視窗裡詢問。
- 側邊欄裡過長的標題在末尾淡出，平時和指標移到上面時都一樣，不再從「…」變成淡出。
- 停在收藏或固定分頁上時，「清除」的提示寫「關閉全部 2 個分頁」，因為這些分頁都不是你正在用的；只關閉一個分割顯示時按一個來說，例如「關閉另一個分割顯示」。
- 閱讀器等待網頁載入時，在另一個分頁按閱讀器會為那個分頁開啟，而不只是取消等待。
- 對選中的文字使用「開啟」時，保留屬於網址本身的括號，例如 en.wikipedia.org/wiki/Mercury_(planet)。
- 網站詢問是否開啟 App 時，不再因為另一個網站幾秒前剛問過而要等待。
- 在自己解析地址的 HTTP 代理後面，深色網頁也能讀取網頁的樣式表。
- 翻譯提示只屬於它所針對的網頁：切換到別的分頁或前往其他網頁時，提示會消失，英文網頁不會再因為上一個分頁而提示「此網頁為中文」。網頁自己標明瞭語言時，除非大部分文字明顯是另一種語言，否則以它標明的為準，所以引用了一些中文的英文文章仍然算英文。翻譯提示和旁邊的搜尋列現在一樣高，在同一條線上。
- 憑證警告的「詳細資訊」會說明真正的問題：憑證已過期（以及過期的日期）、尚未生效、屬於另一個地址、由網站自己簽發，或者頒發者不受你的 Mac 信任。之前過期的憑證會被說成屬於另一個地址。
- PDF 只在網頁也會變暗的時候變暗：取決於「設定 › 外觀」裡的「深色網頁」或這個網站的「深色網頁」選取，並跟隨視窗自己的淺色或深色外觀。在淺色視窗裡開啟的 PDF 不會再是深色的。PDF 工具列裡的月亮按鈕仍然可以切換目前這個 PDF。
- 從側邊欄開啟的「網站設定」與上方的網址列左右兩邊完全對齊，下面的收藏不會再從它的角落露出來。
- 憑證頁上的 SHA-256 指紋按位元組對整齊分行，每行都以冒號結尾，不會再有以冒號開頭的行。
- 指向下載項或在指令列裡移到某一行時，過長的檔名和標題不會再被截得更短；被截斷的下載檔名會在提示中完整顯示。「網站設定」裡的「不安全」和延伸功能安裝失敗的提示在淺色背景上更清楚；沒有延伸功能的個人資料不再顯示「0 個延伸功能」。
- Zigzag 重新開啟的視窗從第一幀起就顯示它的分頁、地址和分割顯示，不會再先閃一下空白的網址列。
- 「切換空間…」（⌥⌘S）清單裡的空間名稱在行中垂直居中。
- 「檢查更新…」不會再一直顯示「正在檢查更新…」：它會給出結果，或者提示在一分半鐘內消失；已準備好的更新只會為 Zigzag 真能拿到的更新版本讓路。
- 在 YouTube、X 或直播聊天這類一直在變的網頁上，「在網頁上尋找」耗電更少，你在別的視窗時它會暫停。
- 延伸功能在你選中文字時給右鍵選單項目起的標題不會再存到磁碟上，來自隱私視窗的內容一概不存，儲存選單項目也不會再拖慢 Zigzag。
- 直接放在個人資料夾裡的檔案開啟成網頁後，只能讀取這個檔案本身，讀不到旁邊的檔案。
- 開啟閱讀器時，在 ⌃Tab 切換器顯示期間按 Esc，會收起切換器並保持閱讀器開啟，不會再把下面的閱讀器關掉。⌃Tab 切換器和「顯示所有分頁」裡，處於閱讀器的分頁顯示的是你看到的文章，而不是下面的原網頁。
- 側邊欄裡的「正在播放」在影片播放時顯示「暫停」，暫停時顯示「播放」，迷你播放器裡靜音或無聲的影片也是如此；你在網頁、迷你播放器或媒體鍵上播放或暫停時，它會跟著變。
- 關掉 macOS 的「下載語言」面板而沒有下載後，翻譯網頁會說明這種語言還沒有下載，並提供「翻譯」按鈕再次開啟面板，而不是讓你稍後再試。
- 「已儲存密碼」在「要儲存密碼嗎？」提示收起後還會停留足夠久，讓你看得到；帶「復原」的提示，例如關閉了 3 個分頁、移除了固定網頁或清除了瀏覽記錄，會停留 7 秒而不是 4 秒，指標停在上面時停留更久。
- 廣告阻擋的網站過濾規則會等所有過濾清單和它們的腳本都下載完，再一起建置。以前第一次開啟時，可能會提早用已經下載好的清單和 App 裡自帶的 Zigzag 修復清單先建置一次，之後再重新建置。([#129](https://github.com/ZigaoWang/zigzag/issues/129))
- 更新暫時無法安裝時，「重新啟動以更新」會提示無法檢查更新，而不是沒有任何反應。
- 「在網頁上尋找」也會標出你展開某個部分（例如摺疊面板或「顯示更多」）後出現的文字裡的符合的結果，不只是網頁新加的文字。
- 在側邊欄裡右鍵點一下網頁時，它的預覽不會再出現在選單旁邊。
- 點一下「使用 Zigzag Mini」後按 ⌘Z 會復原整個選取：網頁回到它的分頁，其他 App 裡的連結也重新在分頁中開啟。
- 側邊欄裡的資料夾展開和收起時，裡面的網頁會像手風琴一樣一起展開、一起收起，下面的行不會再滑到這些網頁上面。
- 本身就是深色設計的網站，把它的「深色網頁」設為「關閉」後，載入時不會再閃白，網頁上方的欄也不會在網頁畫出來之前一直是白色：Zigzag 見過它是深色之後，就會用它自己的深色來載入。淺色網站的載入方式不變。([#250](https://github.com/ZigaoWang/zigzag/issues/250))

## [0.9.0] - 2026-11-14

分割顯示最多放四個網頁，網站可以安裝成獨立的應用，側邊欄可以放在左邊或右邊，分頁在視窗之間移動時保持原樣。深色網頁改用 Dark Reader，廣告阻擋加入了 uBlock Origin 的過濾清單，Cookie 彈出式視窗會自動幫你拒絕，「網站設定」也重新做了，網站的圖片和 PDF 都放在沙盒裡的小程式中讀取。

### 新功能
- 側邊欄底部的「正在播放」卡片可以隱藏了：指標移到上面，點一下末尾的關閉按鈕，或右鍵點一下它選「隱藏」。分頁會繼續播放；等那個分頁開啟別的網頁，或者有別的分頁開始播放時，卡片會再出現。卡片現在和分頁的行一樣排列，高度、對齊和按鈕都相同，也跟隨「設定 › 外觀 › 側邊欄大小」。([#223](https://github.com/ZigaoWang/zigzag/issues/223))
- 離開分頁時，小播放器會從影片的位置變出來，不再是落定後才突然出現在角落。不知道影片位置時，它會從自己所在的角落出來。([#224](https://github.com/ZigaoWang/zigzag/issues/224))
- 小播放器的按鈕在指標移到上面時都會亮起，按下時也會有意見回饋，和 Zigzag 的其他按鈕一樣，和網站名稱用同樣的底色，在任何影片上都看得清。([#224](https://github.com/ZigaoWang/zigzag/issues/224))
- 小播放器可以在它的右鍵選單裡用「關閉小播放器」關掉；影片會在原來的分頁裡繼續播放，提示會告訴你在哪裡重新開啟，也可以復原。「設定 › 分頁」裡的設定現在叫「切換分頁時顯示小播放器」。右鍵點一下小播放器還有回到網站、播放或暫停、最小化和關閉。([#224](https://github.com/ZigaoWang/zigzag/issues/224))
- 「網站設定」在網站名稱下方用一行小字顯示連線是否安全，不再單獨佔一行：安全時顯示「安全連線」，不安全或部分安全時以橙色顯示。點一下它仍會顯示憑證。([#221](https://github.com/ZigaoWang/zigzag/issues/221))
- Zigzag Mini 的紅綠燈後面有了「後退」「前進」和「重新載入」，和瀏覽器視窗一樣：沒有可去的網頁時，「後退」和「前進」會變暗；網頁載入時，「重新載入」會變成「停止」；右鍵點一下「後退」或「前進」會列出那個方向的網頁。([#213](https://github.com/ZigaoWang/zigzag/issues/213))
- 你的延伸功能直接放在「網站設定」裡，在操作按鈕下面，不再單獨佔一頁：點一下一個延伸功能會開啟它的彈出式視窗或執行它，和它的工具列按鈕一樣，上面也有它的標記。在目前網站上不起作用的延伸功能（沒有存取權限、設為「在你點一下它時」，或延伸功能在此網站上已關閉）會變暗，指標移到上面會說明原因；右鍵點一下可以開啟它的選單。「延伸功能」標題可以把它們摺疊成一排前幾個圖示，每個仍然一點就能用，也可以再展開；不超過三個時每個佔一行並顯示名稱，更多時排成一格格圖示，指標移到上面會顯示名稱。延伸功能不超過四個時預設展開，更多時預設摺疊，你選過之後就按你的選取。是否在某個網站上執行延伸功能的開關，現在和「此網站」的其他開關放在一起。([#215](https://github.com/ZigaoWang/zigzag/issues/215))
- 右鍵點一下網頁或側邊欄裡的分頁，就有「翻譯成中文」（你閱讀的語言），翻譯後變成「顯示原文」，不用再開啟「網站設定」。無論 Zigzag 認為網頁是什麼語言都會翻譯，網頁上沒有需要翻譯的內容時也會告訴你。Zigzag 也能認出更多其他語言的網頁：它看的是你能看到的段落，而不是網站的選單或網頁自稱的語言；對文字出現得晚、或不重新載入就換內容的網頁，它會再檢查一次。感謝 [bkonia](https://github.com/bkonia)。([#218](https://github.com/ZigaoWang/zigzag/issues/218))
- AI 應用可以等網頁準備好，也可以在網頁裡按鍵。`wait_for` 會等到某段文字或某個元素出現或消失，或者網頁載入完成，最多等 30 秒；分頁關閉、載入別的網頁，或你點了「停止」時，就不再等。`press_key` 會像你的鍵盤一樣按下 Return、Esc、Tab、方向鍵等按鍵，所以 Return 會提交表單，Tab 會移到下一個欄位；按鍵只會到網頁裡，不會觸發 Zigzag 的鍵盤快速鍵，也不會在密碼欄裡輸入。([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- 從 Arc 匯入時也會帶上每個空間開啟的分頁，順序和 Arc 裡一樣，分割顯示的網頁仍然並排。它們要等你點一下才載入，幾百個分頁不會一下子全部載入，再次匯入也不會把同一個分頁開啟兩次。匯入視窗裡「空間和固定分頁」旁邊的「開啟的分頁」可以不匯入它們。感謝 [alextend](https://github.com/alextend)。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 側邊欄底部的空間圖示變大了，並跟隨「設定 › 外觀 › 側邊欄大小」：「中」比以前稍大一些，「大」明顯更大。感謝 [alextend](https://github.com/alextend)。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 「設定 › 隱私」（有多份個人資料時是「網站資料」）裡的「網站儲存的資料」，標題旁邊新增了搜尋，邊輸入邊找到網站，符合的部分會標出來，找不到時也會說明。每個網站會顯示它儲存了多少資料，清單可以按名稱或大小排序，「全部移除…」會在確認後清除所有網站的資料，搜尋時只清除顯示的網站。要移除單一網站，把指標移到它那一行，點一下出現的垃圾桶，和其他設定行一樣。 ([#207](https://github.com/ZigaoWang/zigzag/issues/207))
- 「設定 › 開發者」的最後新增「功能旗標」，像 Safari 的「開發 › 功能旗標」一樣，列出這台 Mac 上 WebKit 提供的功能旗標：每個都有開關、WebKit 給它的名字和一行說明，分在「穩定」「預覽」「可測試」和「開發者」下面，「成熟」「不穩定」和「內部」收在「全部顯示」裡，還可以按名字或鍵搜尋。只有你改過的功能旗標會被記下，並標上「已變更」，其他的都跟隨 WebKit 的預設設定；「還原預設設定」會把它們全部還原。變更會應用到之後開啟或重新載入的網頁，旁邊有「重新載入所有分頁」。開發者模式開啟時才會顯示。感謝 [micsama](https://github.com/micsama) 提出這個想法，感謝 [vandenbulckjean](https://github.com/vandenbulckjean) 做的開發者設定。([#173](https://github.com/ZigaoWang/zigzag/issues/173))
- 發行說明跟隨 App 的語言；0.9.0 及之前的幾個版本有了中文發行說明。
- 空間的編輯面板（新增空間時也會開啟）會說明：同一份個人資料中的空間共用登入狀態、瀏覽記錄和延伸功能。它的「個人資料」選單裡有「新增個人資料」，一點就給這個空間建一份自己的個人資料，並以空間命名。有多份個人資料時，空間切換器和空間的右鍵選單也會像側邊欄一樣顯示每個空間用的是哪份個人資料。感謝 [spongehah](https://github.com/spongehah)。([#201](https://github.com/ZigaoWang/zigzag/issues/201))
- 開發者模式改為在「網站設定」的 ⋯ 選單、指令列或「顯示 › 開發者」（⌥⇧⌘D）裡選「開啟開發者模式」來開關，「網站設定」的清單裡不再另有一個開關，那個清單是給所有人用的。感謝 [Lakeland97](https://github.com/Lakeland97)。([#198](https://github.com/ZigaoWang/zigzag/issues/198))
- 「網站設定」裡的「深色網頁」從兩個開關變成了一個下拉選單：「自動」跟隨「設定 › 外觀 › 深色網頁」，「開啟」和「關閉」不管設定怎樣都只對這個網站生效，「強制深色」會把看起來已經是深色的網站也畫成深色。選「自動」時，下面會寫出現在是開還是關。以前做過的選取保持不變。感謝 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 為某個網站關閉「深色網頁」時，會讓它顯示淺色外觀，所以跟隨 Mac 淺色或深色的網站，即使 Mac 是深色的也會顯示淺色。沒有開啟深色網頁的地方，網頁跟隨 Mac 的淺色或深色，而不是空間的顏色或私密瀏覽視窗的顏色。你在網站自己的設定裡選的主題由網站儲存，會保持你選的樣子。感謝 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 「開啟 App」現在是一項網站權限，和相機一樣。網頁想開啟某個 App（例如 App Store 或 Zoom）時，Zigzag 會詢問你，可以選「開啟」（僅這一次）、「一律開啟」（以後都開啟這個 App）或「不開啟」。網站問過一次之後，它的「網站設定」裡的「權限」和「設定 › 隱私」裡就會多出「開啟 App」一行，可選「詢問」「允許」和「阻擋」，選「阻擋」後這個網站就打不開任何 App。你自己輸入或開啟的地址仍然會直接開啟對應的 App。感謝 [Lakeland97](https://github.com/Lakeland97)。([#192](https://github.com/ZigaoWang/zigzag/issues/192))
- 「設定 › 延伸功能」裡的「從資料夾安裝…」可以從 Mac 上的資料夾安裝 Chrome 延伸功能。它取代了以前只在開發者模式下才出現的「載入已解壓的延伸功能…」。([#194](https://github.com/ZigaoWang/zigzag/issues/194))
- 「設定 › 延伸功能」會找出 Mac 上 App 裡自帶的 Chrome 延伸功能，例如從 App Store 下載的 StopTheMadness Pro，列在「來自這台 Mac 上的 App」下面，帶一個「安裝」按鈕。延伸功能直接從 App 裡讀取，不會被改動，所以 App 更新時延伸功能也跟著更新。感謝 [Lakeland97](https://github.com/Lakeland97)。([#194](https://github.com/ZigaoWang/zigzag/issues/194))
- 「設定 › 隱私」的網站清單裡，每個網站下面會列出它的權限，和它的「網站設定」一樣可選「詢問」「允許」和「阻擋」，不用開啟網站就能修改或收回權限。感謝 [Lakeland97](https://github.com/Lakeland97)。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- 「設定 › 通用」裡每個已安裝應用的那一行，以及應用自己的「檔案」選單裡，都有「在『Finder’中顯示」，會在它所在的資料夾裡選中這個應用。感謝 [Lakeland97](https://github.com/Lakeland97)。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 把連結、地址或一段文字拖到地址上（側邊欄裡、網頁上方的欄裡、分割顯示網頁的頂條或 Zigzag Mini 都行）：連結或地址會在那裡開啟，其他文字會用你的搜尋引擎搜尋。地址周圍會出現一圈描邊，提示會落在哪裡。感謝 [Lakeland97](https://github.com/Lakeland97)。([#182](https://github.com/ZigaoWang/zigzag/issues/182))
- 「設定 › 外觀」裡的「側邊欄大小」可以把側邊欄設為小、中、大，就像 macOS 自己的側邊欄圖示大小一樣：分頁、資料夾、空間名稱、收藏和地址一起放大或縮小，文字、圖示和每一行都跟著變，選了馬上生效。「中」就是一直以來的大小。感謝 [rocavence](https://github.com/rocavence)。([#183](https://github.com/ZigaoWang/zigzag/issues/183))
- 新分頁可以開在同一網站已有的分頁旁邊：在「設定 › 分頁」裡把「新分頁位置」設為「在同一網站的分頁旁邊」。連結、從指令列開啟的網頁或其他 App 開啟的連結，會排在這個網站最後一個分頁後面；如果那個分頁巢狀在別的分頁下面，就放進同一組。還沒有開啟過的網站，網頁會放在你之前選的位置。感謝 [bkonia](https://github.com/bkonia)。([#188](https://github.com/ZigaoWang/zigzag/issues/188))
- 開發者模式，和 Arc 一樣，給你正在做的網站用。在任一網站的「網站設定」的 ⋯ 選單或指令列裡選「開啟開發者模式」，或者選「顯示 › 開發者 › 為此網站開啟開發者模式」（⌥⇧⌘D）。馬上生效，並彈出提示，可以復原。`localhost` 和 `127.0.0.1` 預設就在開發者模式中，「設定 › 開發者」會列出所有處於開發者模式的網站。處於開發者模式的分頁在側邊欄裡的圖示角上有一個小錘子，顏色跟著空間走，收藏的圖示也有；指標移到上面會顯示網站。網頁上方的欄會用等寬字型顯示完整地址，還有「複製連結」，以及群組排列的工具：帶錯誤計數的 JavaScript 主控台、檢查元素、網頁的外觀和尺寸，以及忽略快取重新載入、清除網站快取或 Cookie 後重新載入。在分割顯示中，或關閉「在網頁上方顯示工具」時，這些工具在網站設定裡；所有工具也都在「顯示 › 開發者」和指令列裡。私密瀏覽視窗不能開關開發者模式。在「設定 › 開發者」裡關掉開發者模式，這些就都不會出現。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- 「網頁尺寸」可以讓開發者模式中的網頁變成真實裝置的尺寸（iPhone、Pixel、Galaxy、iPad）、筆記本或桌上型電腦的視窗尺寸，或者你自己定的尺寸，橫豎都行。這些尺寸在網頁上方的欄裡、「顯示 › 開發者 › 網頁尺寸」裡，也可以在指令列裡按名稱找到；「切換網頁尺寸」（⌥⇧⌘M）會在網頁上次用的尺寸和填滿視窗之間切換。網頁放在一塊背景上，畫出邊緣，按鈕旁邊顯示尺寸：名稱，以及可以點一下並輸入的寬和高，按 ↑ 和 ↓ 每次調 1 點（按住 ⇧ 每次調 10 點）。網頁檢查器會停靠在它旁邊。拖移右邊、底邊或角上的把手可以改成別的尺寸。比視窗還大的尺寸會按那個尺寸排版，再整體縮小顯示，按鈕旁邊會寫出縮放比例（「1920 × 1080，縮放至 54%」）。在「設定 › 開發者」裡可以新增你自己的尺寸。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- 「網頁外觀」可以讓開發者模式中的網頁顯示淺色或深色外觀，不管 Mac 目前是哪種；「顯示列印樣式」會按列印時的樣子排版。⋯ 下面還有：停用 JavaScript、給每個元素加輪廓、使用者代理（iPhone 或 iPad 上的 Safari、Chrome 或 Firefox，只發給處於開發者模式的網站）、用其他瀏覽器開啟（「開啟方式」），以及「在手機上開啟」，也就是網頁在區域網路上的地址的 QR Code，其中的 localhost 會換成這台 Mac 在區域網路上的地址。每個選取只對那個分頁有效，分頁轉到別的網站時暫時擱置，關閉分頁後就沒了。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- 「設定 › 開發者」裡的「信任這台 Mac 上伺服器的憑證」預設關閉，開啟後，這台 Mac 上使用自簽憑證的 https 開發伺服器會直接開啟，不再彈出警告，信任的是它第一次出示的憑證。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#141](https://github.com/ZigaoWang/zigzag/issues/141))
- 空間編輯器裡「效果」旁邊，以及空間的右鍵選單裡，有「使用預設顏色」，可以把空間恢復成建立時的顏色，重新跟隨 Mac 的淺色和深色，去掉漸層、透明和顆粒。顏色改過之後才會出現，按 ⌘Z 可以復原。感謝 [Lakeland97](https://github.com/Lakeland97)。([#190](https://github.com/ZigaoWang/zigzag/issues/190))
- 分割顯示最多可以放四個分頁。把分頁拖到網頁上：拖到邊上佔一半，拖到角上佔四分之一，會有一個帶小標籤的預覽顯示它會落在哪裡。三個分頁是一半加兩個四分之一，四個是田字格；中間的分隔線可以拖移，整組在側邊欄裡只佔一行，重新啟動後也會恢復。感謝 [Lakeland97](https://github.com/Lakeland97)。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 在分割顯示中，拖移網頁的頂條可以移動它：拖到另一個網頁上，兩個互換位置；拖到網頁的邊或角上，它就佔那一半或四分之一；拖到側邊欄的分頁裡，它就離開分割顯示，變成單獨的分頁；拖出視窗，就在新視窗裡開啟（按住 Option 則在 Zigzag Mini 中開啟）。按 Esc 取消，按 ⌘Z 放回原處。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 「放大窗格」可以把分割顯示中的一個網頁臨時放大，蓋在其他網頁上，什麼都不會移動：按住 ⇧ 點一下側邊欄那一行裡它的部分，或者用它頂條上的按鈕，或者按 ⇧⌘↩。點一下旁邊、按 Esc 或再放大一次，就會恢復。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 分割顯示中每個網頁都有自己的網站設定，從它頂條裡地址末尾的按鈕開啟，頂條太窄時在它的 ⋯ 裡。側邊欄網址旁邊的網站設定按鈕對應你目前所在的網頁。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 分割顯示在側邊欄裡的那一行會均勻顯示三四個圖示，指向某個圖示會顯示它的網頁名稱，連按兩下可以給你點的那個網頁重新命名。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 「檔案」選單和網站設定的 ⋯ 選單裡的「安裝為應用」，可以把網站變成「應用程式」資料夾裡的一個獨立應用，在 Dock 和 ⌘Tab 裡有自己的圖示。它會馬上在自己的視窗裡開啟，登入狀態和你在 Zigzag 裡一樣，指向其他網站的連結會在 Zigzag 中開啟。「設定 › 通用」會列出你的應用，可以在那裡移除。感謝 [Lakeland97](https://github.com/Lakeland97)。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 已安裝應用的工具列會用網站自己的顏色，就像 Chrome 和 Safari 裡的網頁 App 一樣，中間顯示應用名稱。可以只隱藏工具列、只留下網頁，視窗按鈕浮在網頁上：用「顯示 › 隱藏工具列」，或者右鍵點一下工具列，或者在「設定 › 通用」裡關掉這個應用的「工具列」開關。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 已安裝應用的視窗在最前面時，會有它自己的選單：「隱藏」和「結束」用的是它的名字，⌘Q 只結束這個應用，瀏覽器的「新增分頁」等選單項目不會出現。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 側邊欄可以放在右邊：在「設定 › 外觀」裡開啟「側邊欄放在右側」，或者選「顯示 › 將側邊欄移到右側」。網頁移到左邊，視窗按鈕留在左上角，面板和小播放器也跟著調整，隱藏的側邊欄會從右邊緣滑出。「顯示側邊欄」按鈕移到網頁上方那一欄的右端，不管側邊欄顯示還是隱藏，它都待在同一個位置。感謝 [Lakeland97](https://github.com/Lakeland97)。([#166](https://github.com/ZigaoWang/zigzag/issues/166))
- 深色網頁改用 [Dark Reader](https://darkreader.org) 的引擎來繪製，帶著它對幾千個網站的修正。網站自己的顏色會被逐一調暗，而不是先用濾鏡把整個網頁反色、再事後修補，所以用新式顏色寫的網站（例如 Cloudflare 的主控台）不會再大半還是淺色。感謝 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 網站設定裡的「強制深色」會把網站畫成深色，哪怕它看起來已經是深色的，適合那些有部分割槽域仍然是淺色的網站。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 廣告阻擋也用上了 uBlock Origin 的過濾清單，由 Ghostery 的開源廣告阻擋引擎比對規則。Zigzag 會自己下載這些清單並保持更新，所以 YouTube 等經常改廣告投放方式的網站，不用等 Zigzag 更新也能正常用。在 YouTube 上，它們取代了 Zigzag 自己的腳本，那個腳本有時會讓影片停在「Something went wrong. Please try again later.」。([#129](https://github.com/ZigaoWang/zigzag/issues/129))
- Cookie 彈出式視窗會自動幫你拒絕：網站的同意彈出式視窗要求的 Cookie，Zigzag 會替你拒絕，只需要隱藏的彈出式視窗就直接隱藏，從來不會替你同意。它認得 OneTrust、Cookiebot、Didomi、Sourcepoint 等一千多種彈出式視窗，用的是 DuckDuckGo 的 [Autoconsent](https://github.com/duckduckgo/autoconsent)，和 DuckDuckGo 瀏覽器用的是同一套規則。想自己處理的話，在「設定 › 隱私」裡把「Cookie 彈出式視窗」設為「不處理」；也可以在某個網站的網站設定裡單獨開關，拒絕過之後那裡會顯示「已在此網站上拒絕」。感謝 [Lakeland97](https://github.com/Lakeland97)。([#175](https://github.com/ZigaoWang/zigzag/issues/175))
- 「網站設定」重新做了。第一頁顯示網站、快捷操作、目前網頁的開關，以及「連線」「權限」「延伸功能」各一行，一眼就能看到概況（「安全」「已允許 2 項」）。每一行點進去都是同一個面板裡的單獨一頁，可以返回。縮放是「− 100% +」，點一下百分比就會把網頁恢復到 100%。感謝 [Lakeland97](https://github.com/Lakeland97)。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- 網站設定裡的「連線」會顯示網站的憑證鏈，從網站一直到根憑證：每張憑證頒發給誰、由誰頒發、有效期、金鑰和 SHA-256 指紋，以及 macOS 是否信任它。普通的 http 網頁只會顯示「不安全」。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- 網站設定裡的「權限」會列出網站請求過的相機和麥克風、位置、通知和彈出式視窗，每項都可以設為「詢問」「允許」或「阻擋」。被阻擋的彈出式視窗會直接攔下，不再提示；「重設權限」會忘掉你給這個網站的所有回答。「延伸功能」會列出你的延伸功能、每個延伸功能是否在這個網站上執行，以及「管理延伸功能」。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- Zigzag Mini 的頂欄會用網頁的顏色，和已安裝應用的工具列一樣，所以深色網站上面不會頂著一條淺色的欄，網頁也和它嚴絲合縫地接在一起。
- 小播放器可以離開視窗：把它拖到螢幕上任何地方，蓋在其他 App 上面也行，它會在每個空間裡都保持在最上面，就像子母畫面一樣。在視窗外鬆手，它會停到最近的螢幕角落；在視窗上鬆手，就和以前一樣停在網頁的角落。感謝 [Lakeland97](https://github.com/Lakeland97)。([#172](https://github.com/ZigaoWang/zigzag/issues/172))
- 影片全螢幕時可以只填滿它所在的網頁，側邊欄和視窗的其他部分都還在：在「設定 › 分頁」裡把「全螢幕影片填滿」設為「網頁」，或者在某個網站的網站設定裡開啟「全螢幕只填滿網頁」，例如只給 YouTube 用。在分割顯示中，影片只填滿它自己那一塊。按 Esc 或播放器自己的按鈕可以結束。感謝 [Lakeland97](https://github.com/Lakeland97)。([#168](https://github.com/ZigaoWang/zigzag/issues/168))
- 分頁在視窗之間移動時保持原樣，不會重新載入：把分頁拖到另一個視窗的側邊欄裡（會有一條線顯示落點），或者拖到它的網頁上。在 Zigzag 外面鬆手，它就在自己的新視窗裡開啟。視窗裡沒有分頁了就會關閉，和 Chrome 一樣，按 ⌘Z 可以把分頁找回來。感謝 [Lakeland97](https://github.com/Lakeland97)。([#167](https://github.com/ZigaoWang/zigzag/issues/167))
- 分頁右鍵選單裡的「在 Zigzag Mini 中開啟」，會把網頁原樣移到 Zigzag Mini 視窗裡，連瀏覽記錄一起，按 ⌘Z 可以把分頁放回去。把分頁拖出視窗時按住 Option 也一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#164](https://github.com/ZigaoWang/zigzag/issues/164))
- 給空間、資料夾或分頁選圖示時，可以在圖示網格下面的輸入欄位裡輸入「cat」或「rocket」這樣的名稱，找到對應的表情符號。點一下一個或按 Return 選中，按 Esc 回到圖示。以前輸入的字母會消失。感謝 [thekevinbrown](https://github.com/thekevinbrown)。([#163](https://github.com/ZigaoWang/zigzag/issues/163))
- 用滑鼠中鍵點一下地址可以關閉目前分頁，和中鍵點一下側邊欄裡它那一行一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#171](https://github.com/ZigaoWang/zigzag/issues/171))
- 休眠分頁的預覽會說明它為什麼休眠、大約釋放了多少記憶體，例如「為省記憶體已休眠，釋放了約 180 MB。」。它的圖示外面換成了一圈均勻的細虛線，不再是粗點。([#140](https://github.com/ZigaoWang/zigzag/issues/140))
- 「Zigzag 已更新」的提示 15 秒後會自己消失，和通知一樣，滑鼠指標停在上面時不會消失。「新功能」仍然在「輔助說明」選單裡。
- 「變更圖示」裡的第一個選項顯示網站自己的圖示，一看就知道它是用來恢復網站圖示的。

### 修正
- 開啟過 Tampermonkey 的彈出式視窗後，Tampermonkey 又能正常用了。之前彈出式視窗會斷開腳本和它之間的每個連線，腳本就每秒幾百次地重新連線，選單命令也不顯示。
- 分割顯示時，如果網址列在網頁上方、並且關閉了「無邊框網頁」，每個網頁和它的按鈕、地址條現在是一整張卡片，用網頁自己的顏色，不再像一條浮在視窗上的橫條。按鈕離卡片的圓角遠了一點，網址列也會填滿按鈕之間的空間。
- PDF 閱讀器的深色網頁會保留圖片原本的樣子，照片不會再變成底片。文字和線條照樣變深，掃描的網頁也一樣。([#226](https://github.com/ZigaoWang/zigzag/issues/226))
- 網頁想開啟 App 時的詢問，會出現在 Zigzag Mini 或已安裝 App 的視窗裡、它自己的網頁上方。以前會出現在後面的瀏覽器視窗裡，所以在 Zigzag Mini 裡點 claude.ai 的「Open Claude」好像沒反應。
- 指標移到視窗邊緣時，隱藏的側邊欄會更快出來；視窗旁邊有另一塊螢幕、指標稍微衝到那塊螢幕上時也一樣。([#206](https://github.com/ZigaoWang/zigzag/issues/206))
- 隱藏的側邊欄滑出或收回時不再閃：以前它可能先在要去的位置（出來或消失）顯示一幀，再滑過去，看起來像是開啟、關上又開啟。([#206](https://github.com/ZigaoWang/zigzag/issues/206))
- 網頁上開啟 App 的按鈕（例如 claude.ai 登入後的「Open Claude」）在你點一下時總會詢問，即使網頁剛剛的詢問被擱置了。
- 網頁 App 會比 Zigzag 的選單先收到自己的鍵盤快速鍵，和 Safari、Chrome 一樣：Google 文件裡的 ⌘A、⌘B，Slack、Linear、Notion 裡的 ⌘K，用 ⌘[ 縮排等等。只有瀏覽器自己的鍵盤快速鍵（新分頁、重新開啟關閉的分頁、視窗、網址列、重新載入、空間、結束）無論網頁想不想要都歸 Zigzag；你在「設定 › 鍵盤快速鍵」裡改過的鍵盤快速鍵，換了按鍵也照樣歸瀏覽器。([#219](https://github.com/ZigaoWang/zigzag/issues/219))
- 網頁自己的「列印」按鈕能用了，和 Safari 一樣：成績單或收據頁上的「列印」會像 ⌘P 一樣在視窗上彈出列印面板，網頁會等你列印完或取消。
- Zigzag Mini 也有了「網站設定」，和瀏覽器視窗網址列旁的是同一個按鈕，在頂欄右側「保持置頂」之前。不用先在瀏覽器視窗裡開啟網頁，就能為網站開啟或關閉深色網頁，調整縮放、廣告阻擋或權限，以及清除網站資料。感謝 [Lakeland97](https://github.com/Lakeland97)。([#225](https://github.com/ZigaoWang/zigzag/issues/225))
- 「網站設定」的「憑證」頁內容比視窗高時可以捲動，返回按鈕和標題留在頂部；在憑證鏈裡選另一張憑證時，它的詳細資訊不會再被面板底邊截掉。([#220](https://github.com/ZigaoWang/zigzag/issues/220))
- 視窗旁邊是桌面或另一台顯示器時，快速把指標移到視窗邊緣，隱藏的側邊欄也會一次滑出來。以前指標可能衝出邊緣太遠，側邊欄還沒等你的手移回來就縮回去了，或者衝得太快視窗根本沒注意到；現在指標有一點時間移回來，側邊欄會一直留著。([#206](https://github.com/ZigaoWang/zigzag/issues/206))
- 動畫用同一套節奏：按下和停留大約十分之一秒就有反應，開關這類小變化稍長一點，面板和選單從開啟它們的地方長出來、走得比來得快，側邊欄、提示和視窗布局都沿同一條曲線滑動。切換空間時，視窗的顏色、漸層和顆粒一起淡變，開關的圓鈕和顏色同步移動，什麼都不會彈跳。開啟「減少動態效果」時，什麼都不會移動：要麼淡入淡出，要麼直接變過去。([#217](https://github.com/ZigaoWang/zigzag/issues/217))
- 根據一份私下報告做的安全修復：網站的圖片和 PDF 都放在沙盒裡的小程式中讀取；使用者腳本和安裝它們的延伸功能分開執行；廣告阻擋只執行這個版本認可的腳本；網頁不能不經詢問就開啟其他 App；點了「仍然存取」的憑證會顯示為不安全；停止會真正切斷 AI App；延伸功能包和權限檢查得更嚴格。
- 在「網站設定」和 Zigzag 其他面板上的點一下、捲動和指標都只作用於面板本身：它下面的分頁不會再亮起，橫向捲動不會再在背後切換空間，按住面板也不會拖移視窗。([#216](https://github.com/ZigaoWang/zigzag/issues/216))
- 「網站設定」裡的行（例如憑證鏈裡的）之間留出了一點空隙，選中的行和指標所在的行不再連在一起。
- 從 Arc 匯入時只帶來你選的部分：「空間和固定分頁」「書籤」和「開啟的分頁」各管各的；只匯入開啟的分頁時，它們會放進同名的空間，沒有同名的就放進目前空間；你在 Arc 裡關掉的分頁不會再回來。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 每個分頁各自翻譯，「速覽」裡也一樣：在另一個分頁開始翻譯，不會再讓前一個停下；翻譯的提示只在你看著那個網頁時顯示；翻譯不了的網頁會恢復原文，不會停在翻了一半的樣子。([#218](https://github.com/ZigaoWang/zigzag/issues/218))
- 延伸功能給分頁發訊息時，會拿到第一個回答，不會因為網頁上有個只聽不答的使用者腳本而一直等下去。
- 網頁會議裡分享螢幕時，現在可以只分享一個視窗，而不只是整個螢幕。網站請求分享你的螢幕時，Zigzag 會像 Safari 一樣提供「分享視窗…」和「分享螢幕…」，選了哪個，就會出現 macOS 對應的選取器。([#211](https://github.com/ZigaoWang/zigzag/issues/211))
- 子母畫面的影片在你切換到別的 App 或別的桌面時會一直留在螢幕上，像在 Safari 裡一樣浮在所有視窗上面，直到你關掉它。以前它會被下一個 App 擋住，也只留在開始播放的那個桌面上。感謝 [alextend](https://github.com/alextend)。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 沒有分頁的空間會顯示一張空的網頁卡片，帶陰影，顏色也和側邊欄不同，不再是側邊欄的顏色鋪滿整個視窗。感謝 [alextend](https://github.com/alextend)。([#210](https://github.com/ZigaoWang/zigzag/issues/210))
- 這台 Mac 上沒有其他瀏覽器時，匯入視窗會顯示「在這台 Mac 上沒有找到其他瀏覽器」，並提供「選取檔案…」，用來匯入密碼 .csv 檔案或 Safari 的匯出檔案。以前它的選項會全部堆在視窗左上角。([#212](https://github.com/ZigaoWang/zigzag/issues/212))
- 分割顯示的每個網頁四個角都是同樣的圓角，不管挨著視窗的哪條邊、網頁之間的空隙還是上方的工具列：左右排、上下排、三個或四個網頁，側邊欄在左邊或右邊，全螢幕時也一樣。以前挨著視窗邊緣的角是方的，全螢幕時和其他角對不上。 ([#203](https://github.com/ZigaoWang/zigzag/issues/203))
- 側邊欄裡分割顯示的那一行和周圍的分頁對齊了：每個網頁的圖示都在分頁圖示的位置上，第一個正好在上面那些圖示的正下方，有空間時顯示標題，你所在的那一行裡目前網頁會亮起來。已固定清單和資料夾裡也一樣，側邊欄的每種大小都是如此。 ([#203](https://github.com/ZigaoWang/zigzag/issues/203))
- 三個或四個網頁的分割顯示現在可以像兩個網頁的一樣固定、加入收藏和放進資料夾：在側邊欄裡是一行，在收藏裡是一個方塊，每個網頁一個小圖示，按網頁的位置排好。點開後所有網頁按原來的版面配置開啟，重新啟動後還在，取消固定或拖回「分頁」時也保持原樣。以前固定時只會固定其中一個網頁，其餘的留在原處，按 ⌘Z 後還會少一個網頁；現在按一次 ⌘Z 就能把每個網頁放回原位。在固定分割顯示的那一行裡按兩下某個網頁，可以給這個網頁改名。 ([#203](https://github.com/ZigaoWang/zigzag/issues/203))
- 「網站儲存的資料」下的「全部顯示」現在一點就開，網站再多清單也能流暢捲動。以前所有網站的行會一次全部產生，點一下時會卡一下，捲動也很慢。 ([#207](https://github.com/ZigaoWang/zigzag/issues/207))
- 中語智匯（web.zyamoy.com）和其他啟動時要用 FingerprintJS 2 的網站能正常開啟了，不會再一片空白。阻擋廣告和追蹤器的功能會擋下這個函式庫，這些網站少了它就停住了；現在會給它們一個無害的替身，不會透露你 Mac 的任何資訊。 ([#202](https://github.com/ZigaoWang/zigzag/issues/202))
- DeepSeek 不會再提示你檢查瀏覽器外掛了。阻擋廣告和追蹤器的功能會擋下它的遙測請求，它以為是廣告阻擋外掛在搗亂；現在被擋下的遙測會在網頁裡直接得到一個空回應，什麼都不會發出去，網站照常使用。 ([#208](https://github.com/ZigaoWang/zigzag/issues/208))
- 結束再重新開啟 Zigzag 後恢復的分頁，在真正載入之前不會再看起來像已經載入了。網頁沒在執行的分頁，不管是怎麼變成這樣的，現在看起來都一樣：在分頁清單裡，圖示周圍有一圈和休眠分頁一樣的細虛線；固定的網頁和收藏只在網頁真正載入時才有那圈細邊。把指標移到上面，預覽卡片會說明原因：為省記憶體已休眠，或者 Zigzag 重新開啟後還沒有載入。和以前一樣，點一下就會載入。 ([#205](https://github.com/ZigaoWang/zigzag/issues/205))
- 網頁進入全螢幕時頂部不會再先出現一條白邊，進入全螢幕時會測量自身大小的網站能拿到正確的尺寸。
- 設定 › 延伸功能裡會直接寫出延伸功能哪些功能用不了，例如「側邊欄和通知在 Zigzag 裡用不了。」，不再只寫「2 個功能用不了」，把名字藏在提示裡。
- 隱藏的側邊欄不管你把指標移到視窗邊緣有多快，滑出來的樣子都一樣了。以前快速移過去時，指標可能衝出邊緣，側邊欄會滑出、縮回、再滑出；現在快速移動也算是想開啟它，側邊欄會像慢慢移過去時一樣，一次順暢地滑出來。只是路過邊緣時，側邊欄仍然保持隱藏。 ([#206](https://github.com/ZigaoWang/zigzag/issues/206))
- 深色網頁能察覺網站自己切換主題了。一開始是深色、後來用網站自己的主題選單換成淺色的網站，會被畫成深色；換成深色的網站會保持原樣，不用重新載入。感謝 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 網頁載入後換了顏色時，例如深色的應用畫在白色網頁上，或者網站切換了主題，網頁上方的欄、分割顯示的標題列和 Zigzag Mini 的頂欄也會跟著變，不會一直是白色。感謝 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- YouTube Music 在你沒在看的分頁裡也會接著播下一首了。以前每首歌放完就卡在載入，要暫停再播放才繼續：視窗外的網頁載入不了下一首，所以正在播放聲音的分頁現在會留在視窗裡（看不見），小播放器在兩首歌之間消失時也會把網頁留在視窗裡。感謝 [Lakeland97](https://github.com/Lakeland97)。([#199](https://github.com/ZigaoWang/zigzag/issues/199))
- 在「設定 › 通用」裡點「設為預設」後，macOS 一確認按鈕就會更新，不用再點第二次。感謝 [ze-mu-zhou](https://github.com/ze-mu-zhou)。([#195](https://github.com/ZigaoWang/zigzag/issues/195))
- 「翻譯」會翻譯網頁裡所有不是你的語言的內容，不再只翻譯整頁都是別的語言的網頁。英文網頁裡的一段中文或一句日文引語會單獨翻譯，中文網頁裡的英文程式碼保持原樣。只有整頁都已是你的語言時，才會提示「此網頁已是」你的語言。在同一個視窗裡再翻譯一個同語言的網頁，或者從已翻譯的網頁前往另一個網頁後再翻譯，也都可以了。感謝 [Lakeland97](https://github.com/Lakeland97)。([#197](https://github.com/ZigaoWang/zigzag/issues/197))
- 隱藏的側邊欄滑出和收回更順滑了，全螢幕時也一樣。
- 滑出來的側邊欄和固定顯示的側邊欄顏色一致了，不會再偏灰。
- Motrix 延伸功能可以和 Motrix App 配對了。之前點「配對」還沒連到 App 就提示連線失敗：延伸功能認不出 Zigzag 給它自己檔案的地址，現在只在需要的那一項檢查裡給它 Chrome 的地址。
- Tampermonkey BETA 和正式版 Tampermonkey 一樣能用了。以前它一啟動就停住，彈出式視窗打不開，腳本也不會執行；現在它能正常啟動，開啟腳本的 .user.js 地址會出現它的安裝頁，裝好的腳本也會執行，不允許內聯腳本的網站上也一樣。 ([#200](https://github.com/ZigaoWang/zigzag/issues/200))
- 側邊欄在右邊、網址列在側邊欄裡時，網頁會一直延伸到視窗頂部，和側邊欄在左邊時一樣，上面不再多出一條。視窗按鈕在側邊欄頂部那一行的開頭，接著是側邊欄按鈕，後退、前進和重新載入在那一行的末尾，和側邊欄在左邊時同一行。網址列在網頁上方時，它們留在那一欄的開頭。([#166](https://github.com/ZigaoWang/zigzag/issues/166))
- 安裝沒有背景網頁的延伸功能（例如一些只修改網頁的延伸功能）不會再讓 Zigzag 結束。([#194](https://github.com/ZigaoWang/zigzag/issues/194))
- 設定開著時切換「無邊框網頁」，設定不會再保持原來的大小排版：分割槽清單旁邊不再多一條捲軸、下面不再有一條白邊，開關也和搜尋列對齊了。現在設定會隨著網頁留出或收回邊距一起移動，網頁的圓角和陰影也跟著移動，不再直接跳到最終位置。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#184](https://github.com/ZigaoWang/zigzag/issues/184))
- 設為「詢問」的權限每次都會詢問，和 Safari 一樣：你對網站相機、麥克風、位置或通知請求的回答只對目前網頁有效，下次存取時網站會再問一次。「允許」和「阻擋」會保留，可以在網站設定、「設定 › 隱私」，或者網址列的相機按鈕裡用「在此網站上一律允許」來設。感謝 [Lakeland97](https://github.com/Lakeland97)。([#174](https://github.com/ZigaoWang/zigzag/issues/174))
- 網頁內尋找的計數和它實際逐個經過的符合完全一致，和 Safari 一樣：隱藏的文字、腳本和跨兩個段落的詞不再計入，框架裡的符合會計入。網頁載入完成後會重新計數。感謝 [Lakeland97](https://github.com/Lakeland97)。([#180](https://github.com/ZigaoWang/zigzag/issues/180))
- 分割顯示中被放大的網頁，在網頁互換、移動或改變版面配置時會回到原位，和有網頁加入或離開時一樣。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 網址列在網頁上方、分割顯示上下排列時，放大上面的網頁不會再讓那一欄自己的按鈕和地址又出現在旁邊。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 小播放器的視窗在另一個空間時，它會去螢幕的角落，而不是一個你看不見的視窗的角落；在那個視窗原本所在的位置鬆手，也不會再吸附過去。小播放器拿著鍵盤焦點時關閉視窗，不會再讓那個視窗閃到前面一下。([#172](https://github.com/ZigaoWang/zigzag/issues/172))
- 速覽的周圍會用網頁自己的顏色，和分割顯示的網頁一樣，所以深色網頁的頂部不會再有一條淺色的條。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 延伸功能在網頁右鍵選單裡的專案只出現一次，不會重複兩次（例如 Bitwarden 的）。感謝 [rocavence](https://github.com/rocavence)。([#186](https://github.com/ZigaoWang/zigzag/issues/186))
- 重啟安裝更新後，之前開啟的一切都會恢復，包括 Zigzag Mini 視窗；你的視窗、空間、分頁和分割顯示會在更新重啟 Zigzag 的那一刻儲存下來。
- 關掉深色網頁時，本身就是深色的網站，它上方的欄、Zigzag Mini 的頂欄和已安裝應用的工具列也會恢復成深色，而不是白色。感謝 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 側邊欄在右邊、網址列在分頁旁邊時，網頁上方那一條不再只孤零零地放著視窗按鈕：後退、前進和重新載入緊跟在後面，和網頁上方的欄一樣。感謝 [Lakeland97](https://github.com/Lakeland97)。([#181](https://github.com/ZigaoWang/zigzag/issues/181))
- 網站設定裡很長的網站名稱不會再丟掉開頭（「…mini.google.com」）：它會稍微縮小以完整顯示，子網域比表明網站歸屬的網域名稱顏色更淡；只有還是放不下時，才會省掉整段子網域，網域名稱本身永遠不省。完整名稱在工具提示裡，VoiceOver 也會讀出。速覽、Zigzag Mini、分割顯示網頁的頂條和已安裝應用的欄也會完整保留網站的網域名稱，被截短的長個人資料名稱在指標停留時會完整顯示。感謝 [Lakeland97](https://github.com/Lakeland97)。([#189](https://github.com/ZigaoWang/zigzag/issues/189))
- 地址在網頁上方時，分割顯示中被放大的窗格會把它的頂條（地址和按鈕）一起帶到上面，不再把頂條留在那一欄裡。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 從分割顯示的窗格開啟的網站設定，會在窗格移動時關閉（例如分割顯示結束、窗格被放大或兩個窗格互換），不再停留在窗格頂條原來的位置。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 一個視窗裡開著網站設定或下載時，在另一個視窗裡點一下同一個按鈕，第一次點一下就會在那裡開啟，而不只是關掉另一個視窗裡的。連結預覽和閱讀器裡的 Esc 也不會再等另一個視窗裡開著的面板。
- 已安裝應用的視窗剛關閉後，從 Dock 或 Finder 再次開啟它，會開啟它的視窗，不會只剩下一個沒有視窗的 Dock 圖示。([#165](https://github.com/ZigaoWang/zigzag/issues/165))
- 在分割顯示中把固定網頁的窗格拖出視窗，不會再開啟一個空視窗並卸載那個固定網頁。固定網頁屬於每個視窗，所以它會留在原處。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 在「顯示所有分頁」中，固定網頁和分頁群組成的分割顯示，卡片上會顯示兩個網頁，各在自己那一邊；你在固定網頁上時，選中的也是這張卡片。以前只顯示分頁。
- 開著延伸功能瀏覽一段時間後，後退、前進或點一下連結不會再讓 Zigzag 當機。以前每換一次網站，延伸功能的腳本就可能多出一份副本，多到最後沒法交給新網頁。感謝 [Lakeland97](https://github.com/Lakeland97)。([#178](https://github.com/ZigaoWang/zigzag/issues/178))
- 開啟深色網頁時，自帶深色外觀的網站（例如 GitHub 或 YouTube Music）會完全保持原樣，哪怕網頁上內容很少，也不會被塗成半淺半深。第一次存取或重新啟動後，它不會再在深色主題出現前閃白一下，上方的欄也是深色的。Zigzag 會按個人資料記住哪些網站是深色的，清除網站資料或瀏覽記錄時一併忘掉。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 在分割顯示中，滑鼠的後退和前進按鈕以及輕掃手勢，會作用於指標下面的網頁，並讓它成為目前網頁，而不是作用於你上一次所在的網頁。感謝 [Lakeland97](https://github.com/Lakeland97)。([#170](https://github.com/ZigaoWang/zigzag/issues/170))
- 分割顯示中每個網頁上方的頂條在深色網頁上也看得清：地址和按鈕會變成淺色，和網頁上方的欄一樣。([#160](https://github.com/ZigaoWang/zigzag/issues/160))
- 側邊欄隱藏時，指標只是路過視窗邊緣、要去別處（例如那一邊的另一台顯示器），不會再把側邊欄拉出來停在那裡。指標停在邊緣或剛越過邊緣時側邊欄才會開啟，指標離遠了才會收起。編輯地址時、網站設定或下載開著時，或者指令列開著時，側邊欄也不會再從下面滑進來。感謝 [vandenbulckjean](https://github.com/vandenbulckjean) 的修復。([#176](https://github.com/ZigaoWang/zigzag/issues/176))
- 「顯示所有分頁」開啟時很流暢，第一次也是，關閉並切到另一個分頁時也不會卡一下。
- 速覽的頂條和分割顯示的一樣細，邊框也更細，網頁能用的空間更大。速覽裡的網頁保留各自的捲軸，和 Safari 一樣，不再給每個網頁都加上一條一直顯示的捲軸。
- 網頁頂部的提示消失時會滑回上面，和出現時的方向一樣，而不是突然消失。帶按鈕的提示（例如「復原」或「固定此網頁」）有關閉按鈕，關閉固定分頁後的提示也更短了。
- 視窗比較矮時，設定裡的分割槽清單可以捲動，不會超出底部。感謝 [Lakeland97](https://github.com/Lakeland97)。([#169](https://github.com/ZigaoWang/zigzag/issues/169))
- 在「設定 › 隱私」裡，切換「阻擋廣告和追蹤器」時，開關會一直留在右邊緣。
- 延伸功能一開啟就知道有哪些固定分頁和收藏，所以 1Password 的通行密鑰等延伸功能功能在它們上面也能用，不會再報「Tab not found」。
- Cloudflare 的「確認你是真人」驗證（Turnstile）不會再在每次續期時記錄一條錯誤，例如在 linux.do 上。

## [0.8.6] - 2026-11-12

### 新功能
- 設定的各個分割槽歸到了幾個標題下：瀏覽器、工具、隱私與安全和進階。

### 修正
- 在 macOS 27 上，即使是 Dashlane 或 1Password 這樣的密碼管理器（而不是 Zigzag）負責填寫，登入欄也會顯示鑰匙圖示並開啟 Mac 的自動填寫面板，可以在那裡選它的登入資訊。([#57](https://github.com/ZigaoWang/zigzag/issues/57))
- ⌘Z 和 ⇧⌘Z 會先交給網頁處理，所以 Google 表格這樣的網頁 App 可以復原它們自己的變更。網頁不處理這個按鍵時，Zigzag 自己對側邊欄的復原仍然有效。感謝 [Lakeland97](https://github.com/Lakeland97)。
- Google 表格開啟後不會再過一會兒就變模糊：網頁現在知道自己所在視窗的大小了。([#161](https://github.com/ZigaoWang/zigzag/issues/161))
- 開啟深色網頁時，新分頁和從休眠中喚醒的分頁不會再閃白，網站儲存的深色配色會在第一幀就檢查。感謝 [Lakeland97](https://github.com/Lakeland97)。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 載入進度條回到了網頁頂部；0.8.5 把它畫到了底部。
- 在「變更圖示」裡，再點一下一次已選中的圖示，或者刪掉表情符號，就會恢復網站自己的圖示。([#153](https://github.com/ZigaoWang/zigzag/issues/153))

## [0.8.5] - 2026-11-12

### 新功能
- 在「設定 › 自動化」裡開啟後，AI 應用可以透過 MCP 使用 Zigzag：列出、開啟和讀取你的分頁，截圖，點一下和輸入。它只在這台 Mac 上可用，需要金鑰，並且永遠不會碰私密瀏覽視窗、密碼或 Zigzag 自己的網頁。被 AI 應用使用的分頁會顯示出來，並帶有「停止」。「複製設定」和「複製提示文字」讓你貼上一次就能連上一個應用。([#99](https://github.com/ZigaoWang/zigzag/issues/99))
- 設定分了組，「自動化」有了自己的面板。([#99](https://github.com/ZigaoWang/zigzag/issues/99))
- 可以給分頁、固定分頁或收藏換上自己的表情符號或符號：右鍵點一下 › 「變更圖示…」，用「使用網站圖示」換回來。([#153](https://github.com/ZigaoWang/zigzag/issues/153))
- 第一次存取之後，深色網頁會用淺色網站自己配色的深色版本來繪製它，照片和顏色保持真實，網頁從第一幀起就是深色的。對讀不出配色的網站，仍然用原來的濾鏡。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 深色網頁對框架裡的圖片、Web 元件和背景處理得更好，還新增了純黑背景選項。([#134](https://github.com/ZigaoWang/zigzag/issues/134))
- 小播放器可以從任何邊或角調整大小，會吸附到網頁的角落（按住 ⌘ 可以放在任何位置），記住大小和位置，並支援空格鍵和 Esc。([#156](https://github.com/ZigaoWang/zigzag/issues/156))
- 在 Chrome 線上應用程式商店裡，商店自己的按鈕會顯示「新增到 Zigzag」，並透過 Zigzag 安裝。感謝 [philigrin](https://github.com/philigrin) 找到了做法。([#130](https://github.com/ZigaoWang/zigzag/issues/130))
- 關閉一個摺疊了巢狀分頁的分頁時，巢狀的分頁也會一起關閉，可以復原。([#155](https://github.com/ZigaoWang/zigzag/issues/155))

### 修正
- 資料夾裡的網頁開著時，資料夾也能重新合上了。([#154](https://github.com/ZigaoWang/zigzag/issues/154))
- 小播放器只會跟隨你正在看的影片，不會跟隨你離開的網頁上那種靜音預覽。([#156](https://github.com/ZigaoWang/zigzag/issues/156))
- 雙指輕掃後退和前進的方向和你的 Mac 捲動方向一致，和 Safari 一樣。感謝 [philigrin](https://github.com/philigrin)。([#147](https://github.com/ZigaoWang/zigzag/issues/147))
- 嵌入在網頁中、來自你從沒開啟過的網站的內容也能拿到它的 Cookie，所以分享的聊天作品之類的嵌入內容能開啟了。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#143](https://github.com/ZigaoWang/zigzag/issues/143))
- 停靠在側邊的網頁檢查器會留在它自己的分頁上，不會被網址列擋住。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#148](https://github.com/ZigaoWang/zigzag/issues/148))
- 網址列在網頁上方時，顯示和隱藏側邊欄的滑動很流暢，地址末尾也留有空間。感謝 [vandenbulckjean](https://github.com/vandenbulckjean)。([#151](https://github.com/ZigaoWang/zigzag/issues/151))
- 當你唯一的 Chrome 系瀏覽器是 Vivaldi、Arc 或某個測試版時，1Password 也能連上它的 Mac App。([#145](https://github.com/ZigaoWang/zigzag/issues/145))

## [0.8.4] - 2026-11-11

### 新功能
- 「密碼…」會在網頁的輸入欄旁直接開啟 Mac 的自動填寫面板，由 macOS 填寫登入資訊。它也在輸入欄右鍵選單的「自動填寫」下，以及登入欄的鑰匙圖示上。([#132](https://github.com/ZigaoWang/zigzag/issues/132))
- Zigzag 會阻擋 YouTube 廣告，而且不會影響 YouTube 自己的對話方塊和捲動。如果你用了 uBlock Origin Lite 或 AdGuard 這類廣告阻擋延伸功能，在 YouTube 上會交給它處理。([#129](https://github.com/ZigaoWang/zigzag/issues/129))
- 從有多份個人資料的 Chrome 或其他瀏覽器匯入時，每份個人資料都會變成一個以它命名的空間。再次匯入會加到同樣的空間裡。([#131](https://github.com/ZigaoWang/zigzag/issues/131))
- 「輔助說明 › 鍵盤快速鍵」會開啟鍵盤快速鍵清單。([#122](https://github.com/ZigaoWang/zigzag/issues/122))
- 設定搜尋可以用你習慣的說法找到啟動、主頁、深色模式和預設瀏覽器的設定。([#121](https://github.com/ZigaoWang/zigzag/issues/121))
- 被 Zigzag 休眠的分頁，圖示外面會有一圈虛線，和 Chrome 一樣，指標指向時會說明原因。([#140](https://github.com/ZigaoWang/zigzag/issues/140))

### 修正
- 背景分頁不會再因為耗電多而毫無預警地被休眠：Zigzag 會先提示它 2 分鐘後休眠，並提供「保持喚醒」讓它繼續執行。安靜的分頁也不會再替別的分頁背鍋。([#140](https://github.com/ZigaoWang/zigzag/issues/140))
- Mac 上開著代理（例如 Clash）時，地址輸錯了會提示 Zigzag 打不開這個網站並指出是代理，而不是怪到網路頭上。伺服器返回空錯誤時會顯示錯誤網頁，而不是一片空白。([#137](https://github.com/ZigaoWang/zigzag/issues/137))
- 入門指南和 App 對上了：概覽顯示的是真實網頁，指南留在視窗裡面，每一步都會寫出你設定的鍵盤快速鍵。([#133](https://github.com/ZigaoWang/zigzag/issues/133))
- 分割顯示中的固定網頁在側邊欄裡只顯示為一行。([#114](https://github.com/ZigaoWang/zigzag/issues/114))
- 很窄的分割顯示窗格也會保留地址和關閉按鈕。([#115](https://github.com/ZigaoWang/zigzag/issues/115))
- 開關開啟時會填上你的強調色。([#116](https://github.com/ZigaoWang/zigzag/issues/116))
- 沒有延伸功能時，網站設定會提供「取得延伸功能」。([#117](https://github.com/ZigaoWang/zigzag/issues/117))
- 中文裡所有地方的 profile 都統一叫「個人資料」，翻譯那一行會寫出語言名稱。([#118](https://github.com/ZigaoWang/zigzag/issues/118))
- 「新增空間」在所有地方的寫法都一樣了。([#119](https://github.com/ZigaoWang/zigzag/issues/119))
- 瀏覽記錄在每一行只顯示一次時間。([#120](https://github.com/ZigaoWang/zigzag/issues/120))
- 網站資料的標籤去掉了一個多餘的句號。([#122](https://github.com/ZigaoWang/zigzag/issues/122))
- 指令列裡「設定」只列出一次，各行也不會再用灰字重複自己的標題。([#135](https://github.com/ZigaoWang/zigzag/issues/135), [#136](https://github.com/ZigaoWang/zigzag/issues/136))
- Zigzag Mini 的最近清單不再列出載入失敗的網頁。([#136](https://github.com/ZigaoWang/zigzag/issues/136))

## [0.8.3] - 2026-11-11

### 新功能
- 側邊欄的 + 按鈕，以及在側邊欄空白處右鍵點一下，都會開啟 Zigzag 自己的選單：新增分頁、新增資料夾和新增空間…，帶各自的鍵盤快速鍵。([#100](https://github.com/ZigaoWang/zigzag/issues/100))
- Zigzag 會跟隨「增強對比度」和「降低透明度」：線條、邊緣和淺色文字更明顯，面板變成不透明。([#105](https://github.com/ZigaoWang/zigzag/issues/105))
- Claude 的側邊面板可以在 Zigzag 中開啟了，可以登入並和它聊天。([#112](https://github.com/ZigaoWang/zigzag/issues/112))

### 修正
- 隱藏 YouTube 的廣告阻擋程式警告後，網頁可以重新捲動了。([#113](https://github.com/ZigaoWang/zigzag/issues/113))
- 最小化的小播放器會繼續播放靜音或無聲的影片。([#111](https://github.com/ZigaoWang/zigzag/issues/111))
- ⌃Tab 切換器留在側邊欄旁邊的網頁上，分頁多時會分行排列。([#110](https://github.com/ZigaoWang/zigzag/issues/110))
- 網站設定不會再把某個操作單獨留在一行，網站開關的間距也和 Zigzag 其他地方一致了。([#104](https://github.com/ZigaoWang/zigzag/issues/104))
- 設定裡的刪除按鈕在指標指向某一行時出現，所有地方都一樣。([#101](https://github.com/ZigaoWang/zigzag/issues/101))
- 有多份個人資料時，「設定 › 密碼」讀起來更清楚；視窗窄時，鍵盤快速鍵的提示會換行；中文裡「填寫」統一用一個詞。([#106](https://github.com/ZigaoWang/zigzag/issues/106), [#107](https://github.com/ZigaoWang/zigzag/issues/107), [#108](https://github.com/ZigaoWang/zigzag/issues/108))
- 儲存工作階段時會跳過沒有任何變化的寫入。([#89](https://github.com/ZigaoWang/zigzag/issues/89))

## [0.8.2] - 2026-11-11

### 修正
- 網址列在網頁上方時，分割顯示只有一套控制元件：每個網頁自己的欄會併入頂部那一行，不再重複顯示後退、重新載入和地址。([#97](https://github.com/ZigaoWang/zigzag/issues/97))
- iCloud 密碼等需要和 Mac 上某個 App 通訊的延伸功能，在每份個人資料裡都會保持連線，不會過幾分鐘就要你輸入新的驗證碼。([#98](https://github.com/ZigaoWang/zigzag/issues/98))
- 「密碼…」會一直開著，直到你選了一個登入資訊或去做別的事，不會一開啟就關上。([#96](https://github.com/ZigaoWang/zigzag/issues/96))
- 你開啟過的固定網頁，即使所在的資料夾合上了，也會顯示在資料夾下面，和 Arc 一樣。([#94](https://github.com/ZigaoWang/zigzag/issues/94))
- 按住 ⌥⌘ 拖移可以從視窗的任何地方移動視窗，設定和空視窗也一樣。([#95](https://github.com/ZigaoWang/zigzag/issues/95))
- Zigzag 啟動快了一點，「輔助說明 › 報告問題」產生的卡頓報告會說明當時在執行什麼。([#89](https://github.com/ZigaoWang/zigzag/issues/89))
