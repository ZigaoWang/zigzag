# 변경 기록

CHANGELOG.md를 한국어로 옮긴 Zigzag의 릴리스 노트입니다. 앱에는 사용 중인 버전의 노트가 표시되고, [zigzagbrowser.com/release-notes](https://zigzagbrowser.com/release-notes)에서 모든 버전을 볼 수 있습니다. 0.9.6 이전 버전은 영어로 [CHANGELOG.md](../../../CHANGELOG.md)에 있습니다.

## [Unreleased]

### 새로운 기능
- 웹 링크에서 찾아보기를 사용하면(Mac의 트랙패드 설정에 따라 세게 클릭하거나 세 손가락으로 탭) 링크 옆에 페이지 미리보기가 나타납니다. 미리보기를 클릭하면 탭에서 열립니다. 설정 › Zigzag Mini의 ‘링크 미리보기’에서 페이지 위의 Mini나 Mini 윈도우에 표시할 수도 있고, ‘미리보기를 클릭하면’에서 그 자리에서 페이지를 사용하도록 할 수 있습니다. ‘끔’을 선택하면 Mac의 기본 미리보기를 그대로 씁니다. [ghostflyby](https://github.com/ghostflyby) 님께 감사드립니다. ([#1047](https://github.com/ZigaoWang/zigzag/pull/1047))
- 설정 › 사이드바에 '스페이스 이름'이 생겼습니다. 지금까지처럼 켜져 있으며, 끄면 탭 위의 스페이스 이름이 사라지고 탭이 위로 올라옵니다. 그때는 사이드바의 빈 곳을 오른쪽 클릭해 고정된 탭을 가리거나 정렬할 수 있습니다. ([#1051](https://github.com/ZigaoWang/zigzag/issues/1051))

### 변경 사항
- 페이지 안 Mini의 방문 기록 처음에서 뒤로 가면 이제 Mini가 닫힙니다. 링크를 ⇧-클릭해 연 Mini도 마찬가지입니다. 뒤로 버튼, 단축키, 쓸어넘기기 모두 됩니다. 전에는 아무 일도 일어나지 않았습니다. [ghostflyby](https://github.com/ghostflyby) 님께 감사드립니다. ([#1047](https://github.com/ZigaoWang/zigzag/pull/1047))
- 설정에 사이드바 섹션이 따로 생겨 모양에 있던 사이드바 설정이 모였고, 모양은 윈도우, 주소 막대, 웹사이트로 묶였습니다. 모든 설정은 그대로 있으며 선택한 값도 그대로입니다. ([#1048](https://github.com/ZigaoWang/zigzag/issues/1048))

### 수정 사항
- 화면 가장자리에서 나오는 사이드바 옆의 페이지를 클릭한 뒤 포인터를 치워도, 페이지가 사라질 때 브라우저 창이 앞으로 나오지 않고 제자리에 있습니다. ([#1015](https://github.com/ZigaoWang/zigzag/issues/1015))
- 미니 플레이어가 저절로 사라지거나 직접 닫거나 최소화했을 때, 다른 데스크탑이나 Dock에 있는 Zigzag 창이 다시 나타나지 않고 그대로 있습니다. ([#1033](https://github.com/ZigaoWang/zigzag/issues/1033))
- 좁은 Zigzag Mini의 막대에도 이제 항상 드래그할 빈 자리가 있고, ‘…에서 열기’ 버튼이 눌려 빈칸이 되지 않습니다. 들어가지 않는 버튼은 막대 끝의 ⋯ 메뉴로 옮겨집니다. ([#1045](https://github.com/ZigaoWang/zigzag/issues/1045))
- ‘Zigzag Mini에서 섹션 열기’로 고른 부분이 원래 페이지의 배경 위에, 처음부터 올바른 위치에 나타납니다. 윈도우 크기를 바꾸는 동안 더 이상 이리저리 튀지 않습니다. ([#1046](https://github.com/ZigaoWang/zigzag/issues/1046))
- 스페이스가 하나뿐일 때 사이드바를 옆으로 쓸어넘겨도 더 이상 밀리지 않습니다. 열려 있든 접혀 있든 화면 가장자리에서 나왔든 그대로 있습니다. ([#1052](https://github.com/ZigaoWang/zigzag/issues/1052))
- 잠자는 탭으로 돌아가면 흰색으로 번쩍이지 않고 페이지의 선명한 그림이 보이며, 페이지가 보던 위치에서 나타납니다. Zigzag을 다시 연 뒤에도 같습니다. 준비되기 전에 스크롤하거나 클릭하거나 입력하면 옮긴 위치에 그대로 있습니다. ([#1044](https://github.com/ZigaoWang/zigzag/issues/1044))
- 책갈피 막대 폴더의 메뉴에 있는 페이지를 가운데 버튼으로 클릭하면 이제 막대에서처럼 현재 탭 뒤의 새 탭에서 열립니다. 폴더 안의 폴더와 막대 끝의 » 메뉴에서도 같습니다. ([#1054](https://github.com/ZigaoWang/zigzag/issues/1054))
- New Tab Suspender처럼 탭을 잠재우는 확장 프로그램이 이제 작동합니다. 탭이 실제로 잠자고, 확장 프로그램은 어떤 탭이 잠자는지와 각 탭을 마지막으로 사용한 때를 알 수 있습니다. 화면에 보이는 탭, 소리를 재생하는 탭, 통화 중인 탭, 입력한 텍스트가 있는 탭은 깨어 있습니다. Firefox 확장 프로그램은 탭과 함께 설정을 보관할 수도 있으며, New Tab Suspender의 스위치에 이것이 필요했습니다. 방문하는 사이트를 볼 수 있는 확장 프로그램은 이제 Chrome과 Firefox에서처럼 모든 탭의 주소와 제목을 받습니다. ([#1043](https://github.com/ZigaoWang/zigzag/issues/1043))
- 아이콘으로 접은 사이드바에 포인터를 올리면 이제 열린 사이드바처럼 탭 위에 있는 선 끝에 지우기가 나타납니다. 선도 위아래 아이콘의 한가운데에 놓입니다. ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 아이콘으로 접은 사이드바에서 탭의 ×를 누르면 얼마나 오래 누르든 이제 항상 닫힙니다. 전에는 넓어진 사이드바에서 누르는 동안 ×가 사라져 닫히지 않을 때가 있었습니다. ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 아이콘으로 접은 사이드바에서 포인터를 처음 올려 둔 탭에도 이제 페이지 카드가 나타나고, 닫힌 폴더에서는 안에 든 것이 보입니다. 포인터를 움직이지 않고 탭을 연달아 닫을 때 그 아래로 올라온 Split View에도 ×가 나타납니다. ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 사이드바에서 탭의 ×나 스피커를 가운데 버튼으로 클릭해도 이제 줄의 다른 곳처럼 탭이 닫힙니다. 전에는 아무 일도 일어나지 않았습니다. ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 아이콘으로 접은 사이드바에서 모든 아이콘의 크기가 같아지고, 아래쪽 버튼의 간격이 탭과 같아졌습니다. 다시 접힐 때 주소와 가는 선이 튀지 않습니다. ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- Split View에서 페이지 위로 나온 사이드바를 클릭해도 이제 그 아래 페이지로 바뀌지 않습니다. 뒤로, 다시 로드, 주소는 지금 있는 페이지에 적용됩니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Split View에서 두 페이지 사이의 선을 잡아도 이제 튀지 않고, 이중 클릭으로 크기를 같게 맞춘 뒤 포인터가 조금 미끄러져도 그대로 유지됩니다. Split View를 떠났다가 바로 돌아와도 페이지 위에 빈 카드가 남지 않습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 사이드바를 아이콘으로 접고 주소 막대를 페이지 위에 두었을 때, 윈도우 버튼이 페이지 모서리에 걸치지 않고 막대 안에 놓입니다. 자동으로 가리기에서는 첫 아이콘 위로 내려오지 않고 막대와 함께 사라집니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 페이지가 열려 있는 고정된 탭이나 즐겨찾기를 다른 프로필을 쓰는 창의 사이드바로 끌면 이제 탭을 끌 때처럼 먼저 묻습니다. 페이지가 그곳에서 다시 로드되기 때문입니다. 이전에는 고정된 탭이 묻지 않고 다시 로드되어 입력한 내용이 사라졌고, 즐겨찾기는 취소해도 페이지가 엉뚱한 창에 열린 채로 남았습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- ‘종료하기 전에 묻기’가 켜져 있으면, 페이지를 떠나는 것을 감지하는 웹 앱이 열려 있어도 이제 ⌘Q를 누를 때 묻습니다. 이전에는 어떤 페이지도 묻지 않았는데 Zigzag가 바로 종료될 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 방문 기록을 지울지 묻는 것처럼 Zigzag가 다른 질문을 하고 있을 때 ⌘Q를 누르면, 이제 그 질문을 닫고 종료하기 전에 묻습니다(‘종료하기 전에 묻기’가 켜져 있거나 파일을 다운로드하는 중일 때). 이전에는 Zigzag가 바로 종료되었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 파일을 다운로드하는 동안 Dock이나 다른 앱에서 Zigzag를 종료하면 이제 Zigzag가 앞으로 나와 묻습니다. 윈도우가 Dock에 있으면 다시 나와서 묻습니다. 이전에는 질문이 다른 앱 뒤에 가려지거나 Zigzag가 묻지 않고 종료될 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- ‘종료하기 전에 묻기’가 켜져 있으면, Zigzag Mini나 팝업만 열려 있을 때와 Zigzag 윈도우가 Dock에 있을 때도 이제 ⌘Q를 누르면 묻습니다. Dock에 있을 때는 윈도우 하나가 다시 나와서 묻습니다. 이전에는 Zigzag가 바로 종료되었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 환영 윈도우가 열려 있을 때 ⌘N을 누르거나 Dock의 Zigzag 아이콘을 클릭하면 이제 그 윈도우가 앞으로 나오기만 합니다. 전에는 그때마다 보이지 않는 브라우저 윈도우도 만들어졌고, Arc나 Dia에서 가져온 열린 탭이 그 안에 들어갈 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 다른 탭에서 앱을 열지 묻는 질문이 기다리고 있어도 이제 보고 있는 페이지에서 질문이 나타납니다. 회의 시작 버튼을 클릭하면 바로 그 페이지에서 묻습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 메일이나 앱 링크를 새로운 윈도우로 여는 페이지의 버튼을 클릭해도 더 이상 빈 탭이 남지 않습니다. 클릭한 페이지에서 Zigzag이 묻고, 항상 허용도 그곳에서 쓸 수 있습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 페이지가 앱을 열려고 할 때 항상 허용을 선택하지 않고 열기를 누르면 앱이 한 번만 열립니다. 바로 뒤에 링크를 반복하는 회의 페이지가 앱을 다시 열지 않습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 잠자고 있었거나 macOS가 종료해서 다시 로드 중인 탭으로 돌아갔다가 준비되기 전에 떠나도, 페이지가 보던 위치에서 입력한 텍스트와 함께 나타납니다. 이전에는 둘 다 사라질 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 탭이 잠자고 있었거나 macOS가 종료해서 다시 로드해야 하는 페이지가 오프라인 등으로 로드되지 않더라도, 로드할 수 있게 되면 보던 위치에서 입력한 텍스트와 함께 나타납니다. 이전에는 둘 다 사라졌습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 페이지가 다시 로드되는 동안 입력했다가 보내거나 지운 텍스트가, 로드가 끝난 뒤 입력란에 다시 나타나지 않습니다. 이전에는 그사이 다른 탭에 다녀오면 그럴 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 페이지가 돌아오는 데 너무 오래 걸리거나 중지를 누르면, 마지막 그림이 사라진 뒤 카드에 사이트의 아이콘과 이름이 표시됩니다. 이전에는 카드가 비어 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 백그라운드에서 macOS가 종료한 페이지를 페이지 다시 로드 등으로 이미 다시 로드했다면, 그 탭으로 갈 때 한 번 더 로드되지 않습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Zigzag이 잠재우는 순간에 돌아간 탭은 이제 깨어 있습니다. 이전에는 페이지가 사라지고 눈앞에서 다시 로드될 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 선택한 행에서 ⌘W나 ⌫, '지우기', '다른 탭 닫기', 그룹이나 Split View로 여러 탭을 한꺼번에 닫을 때, 잃을 수 있는 변경 사항이 있는 페이지마다 이제 탭 하나를 닫을 때처럼 '이 페이지를 떠나겠습니까?'라고 묻고, '머무르기'를 누르면 모두 그대로 열려 있습니다. 열려 있는 고정된 페이지나 즐겨찾기를 제거할 때도 묻습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 다른 탭으로 옮겨 간 뒤에도 페이지가 아직 '이 페이지를 떠나겠습니까?'라고 묻고 있을 때 그 탭이나 윈도우를 다시 닫으면, 이제 아무 일도 일어나지 않는 대신 그 질문이 다시 앞에 나타납니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 선택한 탭과 고정된 페이지를 ⌫로 제거한 뒤 ⌘Z 한 번이면 탭뿐 아니라 열려 있던 고정된 페이지도 돌아옵니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 탭 개요가 열려 있을 때 닫기 전에 묻는 페이지가 이제 개요 아래에 가려지지 않고 질문과 함께 표시됩니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 백그라운드 탭에서 불러온 다른 언어의 페이지도 이제 그 탭으로 가면 번역이 제안되고, ‘항상 번역’으로 설정한 언어라면 바로 번역됩니다. 이전에는 보고 있는 탭에서 불러온 페이지만 그랬습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 페이지를 번역하는 동안 진행 상황이 더 이상 ‘실행 취소’나 다른 알림을 밀어내지 않고, 다른 탭으로 가도 그 알림이 사라지지 않습니다. 페이지 번역 제안은 그런 알림이 사라진 뒤에 나타납니다. 페이지 번역에 관한 알림은 이제 그 탭을 떠나면 사라집니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 페이지 번역이 막 시작될 때 링크를 따라가도, 다음 페이지가 원래 언어 그대로인데 번역된 것으로 표시되지 않습니다. 다음 페이지는 평소처럼 번역이 제안되거나 번역됩니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- '지금 재생 중' 카드에서 일시 정지한 탭으로 이동하거나 그 탭을 Zigzag Mini에서 열면 이제 페이지 자체의 재생 버튼이 다시 작동합니다. 이전에는 탭에서 나가 카드의 재생을 누를 때까지 그 탭에서 아무것도 재생되지 않았습니다. 통화나 게임 소리는 페이지에 재생 버튼이 없으므로 페이지를 클릭하거나 키를 누르면 이어집니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 다시 시작한 직후처럼 확장 프로그램의 페이지를 아직 기다리는 탭에서 다른 사이트로 이동하면, 확장 프로그램의 페이지나 확장 프로그램이 없다는 안내로 바뀌지 않고 그 사이트에 그대로 있습니다. 꺼 둔 확장 프로그램의 페이지는 이제 그 사실을 바로 알려 줍니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 느린 링크를 클릭한 뒤 다른 링크를 클릭해도, 새 페이지가 나타날 때까지 주소는 지금 보이는 페이지의 주소로 유지됩니다. 전에는 원래 페이지가 아직 보이는데도 두 번째 링크의 주소로 바뀔 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 업데이트에 관리자 암호가 필요한 Mac에서 Zigzag가 더 이상 갑자기 암호를 묻지 않습니다. 업데이트는 업데이트 카드에서 기다리고, ‘업데이트’를 클릭했을 때만 암호를 묻습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- ‘베타 업데이트’를 끄면 이제 이미 다운로드된 베타도 버려집니다. 전에는 다음에 Zigzag를 종료하거나 재시동할 때 그대로 설치되었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 열린 윈도우가 없을 때도 이제 ‘업데이트 확인…’이 결과를 알려 줍니다. 탭이 있는 윈도우가 열리고 그 안에 결과가 표시됩니다. ‘암호’처럼 Zigzag의 다른 윈도우가 앞에 있으면 브라우저 윈도우가 앞으로 나와 결과를 보여 줍니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Zigzag가 이미 스스로 업데이트를 확인하고 있을 때도 이제 ‘업데이트 확인…’이 결과를 알려 줍니다. 전에는 ‘업데이트 확인 중…’이 결과 없이 사라질 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 업데이트를 찾았지만 다운로드하거나 설치하지 못했을 때, 이제 업데이트를 확인할 수 없다고 하지 않고 업데이트할 수 없다고 알려 줍니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 주문이나 게시물처럼 양식을 보내 열린 페이지를 다시 로드하면 이제 먼저 ‘양식을 다시 보내겠습니까?’라고 묻습니다. 다시 로드해야 하는 페이지로 뒤로 갈 때나, 중단된 페이지 또는 잠자던 탭을 Zigzag가 다시 로드할 때도 마찬가지입니다. ‘취소’를 누르면 아무것도 보내지 않습니다. 이전에는 묻지 않고 양식을 다시 보냈습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 페이지를 열자마자 이름과 암호를 요청하는 사이트의 로그인 시트가 다시 보입니다. 시트가 있어도 보이지 않아 페이지가 끝없이 로드되는 것처럼 보였습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- PDF나 읽기 도우미가 페이지를 덮고 있을 때 사이트 로그인처럼 페이지가 묻는 내용이 이제 맨 위에 표시됩니다. 이전에는 아래에 가려져 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 고정된 페이지나 즐겨찾기에서 ⌘-클릭한 링크가 이제 클릭한 순서대로 탭 맨 위에 놓입니다. 이전에는 거꾸로 놓였습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 다른 스페이스에서도 열어 둔 즐겨찾기에서 ⌘W를 누르면 다른 스페이스로 넘어가지 않고 지금 있는 스페이스에 그대로 머뭅니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 탭 옆에 나란히 둔 즐겨찾기를 다른 스페이스에서 사용하면 이제 단독으로 표시되고, 탭이 있는 스페이스로 돌아오면 둘이 다시 나란히 표시됩니다. 이전에는 다른 스페이스에서 클릭하면 Split View가 끝났습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 즐겨찾기에 둔 Split View를 다른 스페이스에서 열어도 이제 나란히 표시된 상태가 유지됩니다. 이전에는 그곳에서 무언가를 고정하거나 옮기면 한쪽 페이지만 화면에 남을 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 다른 스페이스에 있는 동안 원래 스페이스에서 보던 탭이 닫히거나 옮겨져도, 돌아가면 빈 페이지 대신 그 스페이스에서 가장 최근에 쓴 탭이 표시됩니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 보고 있는 고정된 페이지에서 ‘스페이스로 이동’을 선택하면 이제 일반 탭처럼 옆에 있던 탭이나 바로 전에 보던 페이지로 넘어갑니다. 이전에는 옮긴 페이지가 화면에 남아 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 다른 윈도우나 다른 Mac에서 즐겨찾기를 제거하면 여기에 열려 있던 페이지는 이제 일반 탭이 됩니다. 이전에는 ⌘W나 ×를 눌러도 닫히지 않을 수 있었습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- Split View에서 링크로 연 페이지를, 다른 쪽 페이지를 클릭했다가 돌아온 뒤 ⌘W로 닫으면 이제 링크가 있던 페이지가 돌아오고 Split View가 화면에 그대로 남습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 고정된 페이지 옆에 나란히 둔 탭에서 ‘즐겨찾기에 추가’를 선택하면 그 탭만 추가되고 고정된 페이지는 그대로 고정되어 있습니다. 이전에는 둘 다 즐겨찾기로 옮겨졌습니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 고정된 페이지 옆에 있는 탭을 다른 스페이스로 옮겨도 고정된 페이지에 그대로 머뭅니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))
- 지금 보고 있는 탭을 따라 동작하는 확장 프로그램이 이제 다른 스페이스로 이동할 때도 바뀐 탭을 알아차립니다. ([#1057](https://github.com/ZigaoWang/zigzag/issues/1057))

## [1.1.0] - 2026-12-18

### 새로운 기능
- 페이지의 우클릭 메뉴에서 ‘Zigzag Mini에서 섹션 열기’를 선택하면 레시피의 재료처럼 페이지의 일부만 계속 볼 수 있습니다. 그 부분을 클릭하면 ‘항상 위에 유지’가 켜진 Mini에서 윈도우에 맞게 확대되어 열립니다. Mini 막대의 ‘전체 페이지 보기’로 나머지가 돌아옵니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#784](https://github.com/ZigaoWang/zigzag/issues/784))
- 스페이스의 우클릭 메뉴에서 ‘가나다순 정렬’을 선택하면 고정된 폴더와 고정된 탭이 이름순으로 정렬되며, 폴더가 먼저 오고 각 폴더 안도 정렬됩니다. 고정된 Split View는 함께 유지되고, ⌘Z 한 번으로 모두 되돌릴 수 있습니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 설정 › Zigzag Mini에 'Mini 도구 막대를 사용하지 않을 때 가리기'가 추가되었습니다. 켜기 전까지는 꺼져 있습니다. Mini 윈도우에 페이지 전체가 보이고, 위쪽 가장자리 근처를 가리키면 도구 막대가 내려옵니다. 주소를 편집하거나 페이지에서 찾는 동안에는 내려온 채로 있습니다. 이미 열린 Mini에도 바로 적용되며, 페이지 위에 열린 Mini는 도구 막대가 전과 같습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#979](https://github.com/ZigaoWang/zigzag/issues/979))
- 설정 › 검색 › 검색 포함에서 명령 막대가 검색할 대상을 고를 수 있습니다: 열린 탭, 즐겨찾기, 고정된 탭, 책갈피, 방문 기록, 보관된 탭, 명령. 기본값은 이전처럼 모두 켜져 있으며, 입력한 주소와 웹 검색은 항상 작동합니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- SwitchyOmega의 자동 전환처럼 프록시 확장 프로그램의 PAC 스크립트가 이제 작동합니다. 사이트마다 스크립트가 고른 HTTP, HTTPS, SOCKS 프록시를 거치거나 직접 연결하며, 프록시가 응답하지 않으면 목록의 다음 프록시를 시도합니다. 스크립트 오류는 확장 프로그램에 알려지고, 확장 프로그램이 스크립트를 필수로 하지 않았다면 페이지는 직접 연결됩니다. ([#701](https://github.com/ZigaoWang/zigzag/issues/701))
- 터미널의 코딩 에이전트가 `zigzag` 명령어로 Zigzag를 사용할 수 있습니다. AI 앱과 같은 도구를, ‘AI 앱이 Zigzag를 사용하도록 허용’이 켜져 있는 동안에만, 설정 › 자동화에서 허용한 탭에서만 사용하며, 다른 앱처럼 띠의 중단으로 멈출 수 있습니다. Zigzag › 명령어 도구 설치…로 ~/.local/bin에 연결되고, `zigzag skill`은 에이전트가 알아야 할 내용을 출력합니다. [vandenbulckjean](https://github.com/vandenbulckjean) 님께 감사드립니다. ([#214](https://github.com/ZigaoWang/zigzag/issues/214))
- 설정 › 모양에 'Dock 아이콘이 스페이스를 따름'이 추가되었습니다. 켜기 전까지는 꺼져 있습니다. Dock과 ⌘Tab의 Zigzag 아이콘이 현재 스페이스의 색으로 바뀌고, 다른 앱이 앞에 있는 동안에도 그 색을 유지합니다. 개인 정보 보호 윈도우에서는 바뀌지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#681](https://github.com/ZigaoWang/zigzag/issues/681))
- 고정된 탭의 메뉴에서 '타일로 표시'를 선택하면 그 탭 하나만 즐겨찾기 아래의 타일이 되어, 한 스페이스에서 일부 고정된 탭은 타일로, 나머지는 이름이 있는 행으로 둘 수 있습니다. '행으로 표시'를 선택하면 되돌아갑니다. 행을 타일 사이로 드래그하면 타일이 되고, 타일을 행 사이로 드래그하면 행이 됩니다. 건드리지 않은 고정된 탭은 이전처럼 ‘설정 › 사이드바 › 고정된 탭을 타일로 표시’를 따릅니다. [farfromrefug](https://github.com/farfromrefug) 님께 감사드립니다. ([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- 사이드바를 좁게 드래그하면 아이콘으로 접히고, 더 드래그하면 가려집니다. 접으면 즐겨찾기, 고정된 탭, 탭이 창 가장자리에 아이콘으로 남고, 그 위에 창 버튼과 뒤로, 앞으로, 다시 로드가, 맨 아래에 스페이스가 있습니다. 보기 › 사이드바를 아이콘으로 접기로도 할 수 있고, 사이드바 가리기(⌃S)로 두었던 모습 그대로 돌아옵니다. ([#737](https://github.com/ZigaoWang/zigzag/issues/737))
- 체크 표시와 단축키가 함께 있는 Zigzag 메뉴(스페이스 버튼, 개발자 도구 등)에서 이제 Mac의 메뉴처럼 체크 표시가 맨 앞에 와서 단축키를 가리지 않습니다. ([#737](https://github.com/ZigaoWang/zigzag/issues/737))
- 설정 › 일반의 복원…에서 이제 데이터뿐 아니라 마지막 업데이트 전의 버전으로도 돌아갈 수 있습니다. Zigzag는 업데이트할 때 그 이전 버전 하나를 보관해 두었다가, 업데이트 전의 스페이스, 탭, 방문 기록과 함께 되돌리고 그 버전으로 재시동합니다. 떠나온 버전은 저절로 다시 설치되지 않으며, 더 새로운 버전은 그대로 설치됩니다. [Lakeland97](https://github.com/Lakeland97)님께 감사드립니다. ([#720](https://github.com/ZigaoWang/zigzag/issues/720))
- 설정 › 탭 › ⌃Tab으로 전환할 대상에 세 번째 선택지인 '이 스페이스의 최근 탭'이 추가되었습니다. ⌃Tab이 지금 있는 스페이스에서 최근에 사용한 탭을 즐겨찾기와 고정된 탭까지 포함해 차례로 오가며, 다른 스페이스로 넘어가지 않습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#746](https://github.com/ZigaoWang/zigzag/issues/746))
- 설정 › 개인정보 보호에 개인 정보 보호 윈도우에서 즐겨찾기 및 고정된 탭 보기가 생겼습니다. 끄지 않는 한 켜져 있습니다. 끄면 개인 정보 보호 윈도우의 사이드바에 해당 윈도우의 탭만 표시되고 즐겨찾기, 고정된 탭, 폴더는 보이지 않으며, ⌘1–⌘9도 그 탭만 셉니다. 일반 윈도우에는 항상 표시됩니다. [pranitnaik43](https://github.com/pranitnaik43) 님께 감사드립니다. ([#885](https://github.com/ZigaoWang/zigzag/issues/885))
- 보기 › Split View › 새로운 Split View(⌃⇧=)로 Arc처럼 지금 보고 있는 페이지 옆에 페이지를 엽니다. ⌘T처럼 명령 막대가 열리고, 고르거나 입력한 것이 오른쪽에 Split View로 열립니다. Esc를 누르면 아무것도 바뀌지 않습니다. 설정 › 단축키에서 다른 키를 지정할 수 있습니다. ([#931](https://github.com/ZigaoWang/zigzag/issues/931))
- 보기 › Split View에 패널에 다음 탭 표시와 패널에 이전 탭 표시(⌃⌘] 및 ⌃⌘[)가 추가되었습니다. 지금 있는 패널에 사이드바의 다음 탭이나 이전 탭이 표시되고, 그 자리에 있던 페이지는 자기 행으로 돌아갑니다. 다른 페이지는 그대로라서 한쪽에 메모를 열어 둔 채 다른 쪽에서 탭을 차례로 볼 수 있습니다. ([#932](https://github.com/ZigaoWang/zigzag/issues/932))
- Split View에서 페이지 가운데에 탭을 놓으면 이제 그 페이지 자리를 대신하고, 대신한 페이지는 다시 하나의 탭이 됩니다. 왼쪽에 기사, 오른쪽에 Notion이 있을 때 다른 기사를 왼쪽 페이지 가운데에 놓으면 Split View는 두 페이지로 유지됩니다. 페이지 전체가 강조되고 카드에 ‘여기에 열기’가 표시됩니다. 페이지 가장자리 가까이에 놓으면 전처럼 페이지가 나뉩니다. ([#933](https://github.com/ZigaoWang/zigzag/issues/933))
- ⌘T로 검색하면 열려 있는 Zigzag Mini 윈도우도 나옵니다. Mini의 제목이나 주소 일부를 입력하고 ‘Mini로 전환’을 고르면 그 윈도우가 앞으로 나오며, Dock에 내려 둔 윈도우도 마찬가지입니다. 개인 정보 보호 윈도우에는 그 윈도우의 Mini만 나오고, 설정 › 검색 › 검색 포함에서 열린 탭을 끄면 Mini도 나오지 않습니다. Mini가 열려 있는 동안에는 사이드바의 다운로드 옆에 Zigzag Mini 버튼이 나와 몇 개가 열려 있는지 보여 줍니다. 클릭하면 목록이 나오고, 하나를 고르면 앞으로 나오며 ×로 닫을 수 있습니다. 아이디어를 주신 [bkonia](https://github.com/bkonia) 님께 감사드립니다. ([#304](https://github.com/ZigaoWang/zigzag/issues/304))
- 창이나 메뉴 막대가 응답하지 않을 때를 위해, Dock 아이콘 메뉴의 ‘Finder에서 문제 보고서 보기’가 문제 보고서를 만들어 Finder에서 보여 줍니다. 보고서에는 이제 그 순간 클릭과 키 입력이 어디로 가고 있었는지도 담깁니다. ([#993](https://github.com/ZigaoWang/zigzag/issues/993))
- ⌘-클릭과 ⇧-클릭으로 탭 및 고정된 페이지와 함께 사이드바 폴더를 선택할 수 있습니다. 선택한 행을 함께 끌거나 우클릭 메뉴로 옮기고, ⌘Z 한 번으로 모두 되돌릴 수 있습니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 설정 › 프로필에서 프로필을 드래그하여 순서를 변경할 수 있습니다. 첫 번째 프로필은 맨 앞에 그대로 있습니다. 이 순서는 스페이스의 프로필 메뉴와 스페이스로 이동 등 프로필이 나열되는 모든 곳에서 쓰입니다. 프로필에 기호나 이모지 아이콘도 지정할 수 있습니다. 프로필 시트 위쪽의 그림을 클릭하세요. 아이콘은 프로필 그림이 있던 자리에 표시되며, 순서와 아이콘 모두 iCloud로 동기화됩니다. ([#994](https://github.com/ZigaoWang/zigzag/issues/994))
- 파일 › 다른 브라우저에서 가져오기…에 프로필이 둘 이상이면 Zigzag (업무)처럼 다른 Zigzag 프로필이 나옵니다. 하나를 고르면 내보내고 다시 가져올 필요 없이 그 책갈피를 가져올 위치에서 고른 프로필로 가져옵니다. 그 책갈피 막대는 내 책갈피 막대로, 나머지는 기타 책갈피로 들어오고, 폴더도 함께 오며, 같은 것은 두 번 추가되지 않고, 중지 후 실행 취소로 다시 뺄 수 있습니다. 가져온 프로필은 그대로 남습니다. 책갈피 › 책갈피 가져오기…에도 다른 프로필이 나옵니다. ([#995](https://github.com/ZigaoWang/zigzag/issues/995))
- 설정 › 네트워크에서 프로필마다 프록시를 설정합니다. 시스템은 이전처럼 Mac의 설정을 사용하고, 직접은 Mac에 프록시가 지정되어 있어도 프록시 없이 연결하며, 수동은 입력한 HTTP, HTTPS 또는 SOCKS5 서버를 거칩니다. 사용자 이름과 암호는 선택 사항이며 이 Mac의 키체인에 보관되고, 프록시를 우회할 주소도 지정할 수 있습니다. 개인 정보 보호 윈도우는 해당 프로필의 설정을 사용하며, 설정은 이 Mac에만 남습니다. 프록시를 설정하는 확장 프로그램은 켜져 있는 동안 계속 우선하며, 설정에서 어떤 확장 프로그램인지 알려 줍니다. [Herb-jdk22](https://github.com/Herb-jdk22) 님께 감사드립니다. ([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 설정 › 네트워크에 프로필별 보안 DNS도 생겼습니다. Cloudflare, Google, Quad9 또는 입력한 DNS over HTTPS 서버가 그 프로필의 페이지와 Zigzag 자체 요청의 주소를 암호화해서 찾고, 연결할 수 없으면 암호화되지 않은 조회로 돌아가지 않고 페이지가 로드되지 않습니다. 켜기 전까지는 꺼져 있으며 시스템과 직접에서 작동합니다. 대신 프록시가 주소를 찾는 경우에는 설정에 그렇게 표시됩니다. 이 설정은 이 Mac에만 남습니다. [Herb-jdk22](https://github.com/Herb-jdk22) 님께 감사드립니다. ([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 사이드바에서 행을 끄는 동안 이제 마우스 휠이나 트랙패드로 포인터 아래의 목록을 스크롤할 수 있습니다. 그 창에서도, 끌고 있는 다른 창에서도 되며, 선은 아래로 오는 행을 따라갑니다. 즐겨찾기 위에서는 즐겨찾기가 스크롤됩니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 즐겨찾기나 고정된 탭 타일에 있는 Split View에 이제 세 번째와 네 번째 페이지를 넣을 수 있습니다. Split View의 행에서처럼 탭, 고정된 탭 또는 즐겨찾기를 가운데에 놓으면 됩니다. 어디에 있는 페이지든 다른 페이지의 가운데에 놓을 수 있고, 두 페이지는 놓은 쪽 페이지가 있는 곳에 남습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 이제 모든 탭을 고정하고 즐겨찾기에 추가할 수 있습니다. 설정, 방문 기록 등 Zigzag의 페이지, 빈 페이지, 비어 있는 새 탭도 마찬가지입니다. Zigzag를 다시 시작한 뒤에도 열리며, 고정한 새 탭은 ⌘T처럼 열려, 보고 있는 페이지 위에 새 탭 막대가 나타납니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 페이지가 로드된 고정된 탭이나 즐겨찾기의 오른쪽 클릭 메뉴에 이제 탭처럼 ‘페이지 다시 로드’와 ‘탭 복제’가 있습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 이제 고정된 탭과 즐겨찾기의 메뉴에도 ‘Split View로 열기’가 있고, ‘새로운 Split View’(⌃⇧=)도 쓸 수 있습니다. 페이지는 지금 보고 있는 페이지 옆에 열리고, 고정해 둔 것은 그대로 남습니다. 고정된 Split View나 즐겨찾기의 Split View에서는 새 페이지가 그 Split View에 들어갑니다(최대 네 페이지). ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- ‘패널에 다음 탭 표시’와 ‘패널에 이전 탭 표시’를 이제 고정된 Split View와 즐겨찾기의 Split View에서도 쓸 수 있습니다. 패널은 옆에 있는 고정된 탭이나 즐겨찾기를 차례로 보여 주고, 나간 페이지는 따로 고정된 채 남습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 고정된 Split View나 즐겨찾기의 Split View 옆 페이지에 탭을 놓으면 그 Split View에 들어가고, 페이지 가운데에 놓으면 그 페이지의 자리를 차지합니다. 탭으로 된 Split View와 같습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 페이지가 로드된 고정된 탭이나 즐겨찾기에서도 이제 메뉴와 메뉴 막대에서 ‘페이지 잠재우기’를 쓸 수 있습니다. 라이브 폴더의 페이지 메뉴에도 ‘페이지 다시 로드’, ‘탭 복제’, ‘탭 음소거’, ‘페이지 잠재우기’가 있습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- ⌥를 누른 채 사이드바에서 Split View의 행이나 타일에 있는 페이지 하나를 드래그해 꺼낼 수 있습니다. 그 페이지는 Split View에서 나와 놓은 자리에 따로 놓이고, 다른 탭, 고정된 탭 또는 즐겨찾기의 가운데에 놓으면 그 항목에 합쳐집니다. ⌥ 없이 드래그하면 이전처럼 Split View 전체가 움직입니다. 즐겨찾기에 있는 Split View의 페이지도 고정된 탭처럼 페이지 위의 막대를 드래그해 꺼낼 수 있습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 즐겨찾기나 고정된 탭 타일을 사이드바 목록 위로 드래그해 행처럼 탭이나 고정된 탭의 가운데에 놓으면 Split View가 됩니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 고정된 탭이나 즐겨찾기를 드래그해 모든 윈도우 밖에 놓으면 그 자리의 새로운 윈도우에서 열리고, 원래 있던 곳에 그대로 남습니다. Split View에서 ⌥를 누른 채 꺼낸 페이지 하나도 마찬가지이며, 탭의 페이지는 새로운 윈도우로 옮겨집니다. 새로운 윈도우에서 ⌘Z 한 번이면 모두 원래대로 돌아갑니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 설정 › 사이드바의 ‘화면 가장자리에서 사이드바 표시’ 아래에 ‘윈도우가 있는 데스크탑에서만’이 추가되었으며, 켜기 전까지는 꺼져 있습니다. 켜면 사이드바가 브라우저 윈도우가 있는 macOS 데스크탑과 디스플레이에서만 나타납니다. Zigzag 윈도우가 여러 개일 때는 이제 지금 있는 데스크탑과 디스플레이에 가장 최근 윈도우가 있으면 그 윈도우의 사이드바가 나옵니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#1026](https://github.com/ZigaoWang/zigzag/issues/1026))
- 설정에 네 가지 선택 항목이 추가되었습니다. 모두 지금의 Zigzag 모습 그대로 시작합니다. '‘탭’ 레이블'을 끄면 열린 탭 위의 글자가 가는 선으로 바뀌고, '‘새로운 탭’ 행'을 끄면 사이드바에서 그 행이 사라집니다. '주소 막대 너비'를 '넓게'로 하면 페이지 위 주소가 길어지고, '주소의 별표'를 '포인터를 올리면'으로 하면 주소에 포인터를 올린 동안에만 별표가 보입니다. 고정된 페이지에는 별표가 항상 표시되며, ⌘T는 이전처럼 새로운 탭을 엽니다. ([#1030](https://github.com/ZigaoWang/zigzag/issues/1030))
- 설정 › 모양 › '주소에 표시할 내용'에서 '사이트만' 대신 '전체 주소'를 선택할 수 있습니다. 그러면 사이드바와 페이지 위 막대에 주소의 나머지 부분도 표시됩니다. 사이트는 더 진하게 표시되고, 긴 주소는 끝부분이 잘리며 사이트는 잘리지 않습니다. [farfromrefug](https://github.com/farfromrefug) 님께 감사드립니다. ([#1036](https://github.com/ZigaoWang/zigzag/issues/1036))
- 한 줄에 하나씩 있는 여러 링크를 ⌘T나 주소에 붙여넣으면 첫 번째 행으로 모두 순서대로 탭에서 열 수 있으며, 각 탭은 이동할 때 로드됩니다. 링크 앞에 제목이 있는 줄과 Markdown 링크도 되고, 링크가 10개를 넘으면 먼저 확인하며, ⌘Z 한 번으로 모두 닫힙니다. [farfromrefug](https://github.com/farfromrefug) 님께 감사드립니다. ([#1037](https://github.com/ZigaoWang/zigzag/issues/1037))
- 설정 › 모양 › '빈 페이지에 검색 표시'를 켜면 스페이스에 열린 탭이 없을 때 로고 아래에 검색 필드와 즐겨찾기가 표시됩니다. 처음에는 꺼져 있습니다. 필드를 클릭하거나 입력을 시작하면 바로 그 자리에서 명령 막대가 열립니다. 개인 정보 보호 윈도우에는 필드만 있습니다. [ethdev279](https://github.com/ethdev279) 님께 감사드립니다. ([#1035](https://github.com/ZigaoWang/zigzag/issues/1035))

### 변경 사항
- 사이드바에서 고정 페이지와 폴더를 드래그하면 선이 보여 주는 곳에 정확히 놓입니다. 열린 폴더 이름 바로 아래에 놓으면 맨 위로 들어가고, 마지막 행 아래에서는 오른쪽으로 한 칸 옮기면 폴더 안에 남습니다. 닫힌 폴더 위에서 드래그를 잠시 멈추면 폴더가 열리고, 목록 위나 아래 가장자리에 가까워지면 목록이 스크롤되며, 빈 폴더는 자리를 지키고, ⌘Z 한 번으로 이동을 되돌릴 수 있습니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#729](https://github.com/ZigaoWang/zigzag/pull/729))
- 탭이나 고정된 행을 다른 창의 사이드바로 끌면 그 창의 선이 보여 주는 곳에 놓이고, 고른 탭도 함께 옮겨집니다. 그 창의 고정된 행 사이에 놓은 탭은 거기에 고정되고, 즐겨찾기 위에 놓은 탭은 즐겨찾기가 됩니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 사이드바에서 행을 끄는 동안 반투명한 사본이 이제 포인터 바로 오른쪽 아래에 붙어, 놓일 곳과 들여쓰기를 보여 주는 선이 사본에 가려지지 않고 계속 보입니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#569](https://github.com/ZigaoWang/zigzag/issues/569))
- 화면 가장자리에서 꺼내는 사이드바에서 잠자는 탭의 카드를 클릭하면 이제 그 페이지가 패널 안 바로 그 자리에서 깨어나 바로 입력할 수 있습니다. 깨어 있는 페이지를 클릭할 때와 같습니다. 이전에는 패널이 사라지고 그 탭과 함께 브라우저 윈도우가 앞으로 나왔습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#797](https://github.com/ZigaoWang/zigzag/issues/797))
- 아이콘으로 접은 사이드바에 포인터를 올리면 이제 그 자리에서 바로 넓어지고, 포인터를 치우면 다시 접힙니다. 아무것도 움직이지 않고 아이콘과 버튼 옆에 이름이 나타나며, 주소 막대는 윈도우 버튼 옆에 놓이고 Split View는 페이지마다 한 줄씩 보여 줍니다. 보기 › 사이드바와 사이드바 버튼의 오른쪽 클릭으로 열림, 접힘, 숨김을 고를 수 있습니다. ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))
- 사이드바를 아이콘으로 접었을 때, 즐겨찾기와 탭이 이제 윈도우 버튼 바로 아래에서 시작합니다. 포인터를 올리면 뒤로, 앞으로, 다시 로드와 사이드바 버튼이 윈도우 버튼 옆에, 주소가 그 아래에 나타나고 나머지는 모두 제자리에 있습니다. 스페이스 키의 메뉴는 지금 있는 스페이스를 체크 표시 대신 아이콘과 이름을 강조 색상으로 보여 주어 모든 항목이 나란히 정렬됩니다. ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 사이드바 버튼과 ⌃S가 이제 접힌 사이드바를 숨기는 대신 열고, 열린 사이드바는 설정 › 사이드바 › 사이드바를 닫으면에서 고른 대로 닫습니다. 지금처럼 숨기기 또는 아이콘으로 접기입니다. 보기 › 사이드바에서 접힘이나 숨김을 고르거나, 사이드바가 접히거나 숨겨질 때까지 좁게 드래그해도 이 설정이 정해집니다. 사이드바를 접어 쓰고 있었다면 아이콘으로 접기로 시작하므로 달라지는 것은 없습니다. ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 아이콘으로 접은 사이드바가 더 여유로워졌습니다. 타일과 Split View의 페이지 사이가 이제 4포인트 떨어져 있어, 접혀 있을 때나 넓어졌을 때나 아이콘끼리의 간격이 열린 사이드바의 행 간격과 같습니다. ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 아이콘으로 접은 사이드바에 포인터를 올리면 이제 사이드바 버튼, 뒤로, 앞으로, 다시 로드와 주소가 열린 사이드바와 같은 자리에 나타납니다. 사이드바 버튼은 윈도우 버튼 바로 다음에, 나머지 셋은 반대쪽 끝에 있습니다. 전체 화면에서도 같습니다. ([#1010](https://github.com/ZigaoWang/zigzag/issues/1010))

### 수정 사항
- 화면 가장자리에서 꺼내는 사이드바에서 고정된 탭이나 즐겨찾기의 타일에 포인터를 올려 두면, 이제 탭 행처럼 그 페이지가 사이드바 옆에 나옵니다. Split View나 타일 그룹의 타일에서는 포인터 아래 부분의 페이지가 나옵니다. 제보해 주신 [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#982](https://github.com/ZigaoWang/zigzag/issues/982))
- 라이브 폴더가 링크가 magnet: 링크뿐인 피드 항목도 이제 유지하며, 링크에 들어 있는 이름을 제목으로 씁니다. 항목을 열면 링크 규칙이나 magnet 링크를 여는 앱으로 넘어가고, 탭은 남지 않습니다. 제보해 주신 [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#976](https://github.com/ZigaoWang/zigzag/issues/976))
- ‘핀치하여 모든 탭 보기’가 켜져 있을 때 지도처럼 핀치를 직접 처리하는 페이지에서 핀치 인해도 트랙패드와 터치스크린 모두 모든 탭이 열리지 않고 핀치가 페이지에 남습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#974](https://github.com/ZigaoWang/zigzag/issues/974))
- 주소 막대가 자동 숨기기일 때, 로드할 때 스크롤 보고를 켠 페이지도 스크롤을 따라가고, 창 맨 위의 포인터로 막대가 돌아옵니다. 트랙패드로 모든 탭 보기의 카드를 핀치 아웃하면 그 카드가 열립니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#972](https://github.com/ZigaoWang/zigzag/issues/972))
- 사이드바에서 새 위치로 드래그한 행은 놓은 직후 Mac의 디스플레이가 꺼져도 항상 표시됩니다. 이전에는 목록이 다시 그려질 때까지 보이지 않을 수 있었습니다. ([#969](https://github.com/ZigaoWang/zigzag/issues/969))
- ‘사이트 검색’은 이제 사이트의 텍스트 필드에서 Enter 키를 누르고 도착한 주소에 입력한 내용과 정확히 같은 값을 가진 새 쿼리 매개변수 또는 변경된 쿼리 매개변수가 하나 있으면 그 사이트를 기억합니다. Yandex처럼 일반 HTML 양식을 제출하지 않는 검색창이 있는 사이트도 기억합니다. Enter 키가 시작한 이동을 기다리고, 다른 매개변수에도 입력한 단어가 들어 있거나 이전 주소에 이미 그 단어가 있던 주소는 무시하며, 사이트를 방문하기만 해서 OpenSearch 설명을 가져오지 않습니다. 검색 중에 페이지가 설명을 알려 주면 그 설명을 계속 우선합니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#791](https://github.com/ZigaoWang/zigzag/issues/791))
- 고정된 탭과 즐겨찾기가 수천 개여도 명령 막대에 입력할 때 빠르게 따라옵니다. 이제 글자마다 전부 훑지 않으며, 결과와 주소 자동 완성은 그대로입니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 명령 막대가 자동 완성한 주소 위에 입력해도 나머지 부분이 계속 보입니다. 이전에는 글자마다 잠깐 입력한 부분으로만 돌아갔습니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 고정된 탭과 즐겨찾기가 수천 개여도 변경이나 iCloud 동기화 후 저장할 때마다 윈도우가 잠깐 멈추지 않습니다. [datarip](https://github.com/datarip) 님께 감사드립니다. ([#964](https://github.com/ZigaoWang/zigzag/issues/964))
- 설정 › 개인정보 보호 › 사이트에서 사이트의 사용자 에이전트를 바꾸거나 지우면 이제 사이트 제어에서처럼 열려 있는 탭이 바로 새로고침됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#860](https://github.com/ZigaoWang/zigzag/issues/860))
- 광고 차단 목록과 스크립트를 업데이트할 때 이를 호스팅하는 사이트에 더 이상 "Zigzag"라고 밝히지 않습니다. 이 다운로드와 설정 중에 가져오는 아이콘은 열어 본 페이지와 같은 브라우저 식별 정보를 보냅니다. ([#816](https://github.com/ZigaoWang/zigzag/issues/816))
- 저장된 암호, 쿠키 유지, 같은 사이트의 탭 옆에 여는 새 탭이 이제 shop.bücher.de와 www.bücher.de 같은 국제 도메인 이름의 각 부분을 다른 도메인처럼 하나의 사이트로 다룹니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#857](https://github.com/ZigaoWang/zigzag/issues/857))
- app.localhost, 127.0.0.2, [::ffff:127.0.0.1] 같은 주소에 있는 Mac의 프로그램이 이제 localhost와 127.0.0.1처럼 Zigzag가 확인하는 모든 곳에서 이 Mac으로 취급됩니다. 확장 프로그램의 WebSocket이 그곳에 연결되고, 다운로드 규칙이 그곳으로 링크를 보낼 수 있습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#855](https://github.com/ZigaoWang/zigzag/issues/855))
- 고정된 탭, 즐겨찾기, 설치한 앱에서 Apple이나 SAML 로그인 페이지로 가는 링크가 이제 다른 로그인처럼 그 안에서 열리며, 방문 기록 메뉴는 Google과 Microsoft의 로그인 페이지처럼 사이트의 /login 페이지 같은 로그인 페이지도 이제 표시하지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#858](https://github.com/ZigaoWang/zigzag/issues/858))
- 데이터 내보내기가 긴 기록에서 Zigzag를 멈추게 하지 않습니다. 백업은 백그라운드에서 읽고 인코딩되며, 시간이 걸리면 알림과 취소가 표시되고 그 뒤에 저장 패널이 열립니다. 모든 파일을 저장하지 못한 내보내기는 일부가 남은 채 아무것도 저장되지 않았다고 알리는 대신, 아무것도 남기지 않고 그 사실을 알립니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#839](https://github.com/ZigaoWang/zigzag/issues/839), [#876](https://github.com/ZigaoWang/zigzag/issues/876))
- 큰 백업을 복원해도 Zigzag가 멈추지 않습니다. 파일은 백그라운드에서 읽히고, 수천 개의 폴더, 스페이스, 사이트 규칙도 몇 분이 아니라 순식간에 합쳐집니다. 2GB가 넘는 파일은 읽지 않고 메시지와 함께 거부합니다. ([#830](https://github.com/ZigaoWang/zigzag/issues/830))
- 기본 브라우저로 설정이 이제 macOS가 기본 브라우저를 변경하지 않았을 때(예: 이를 거부하는 관리형 Mac)를 알려 주고 시스템 설정 › 데스크탑 및 Dock을 안내합니다. macOS의 질문을 취소하면 이전처럼 아무 말도 하지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#873](https://github.com/ZigaoWang/zigzag/issues/873))
- 읽기 도우미에서 찾기 막대가 열려 있을 때 Esc를 누르면 이제 찾기 막대만 닫히고 기사는 열려 있습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#918](https://github.com/ZigaoWang/zigzag/issues/918))
- 미니 플레이어는 이제 탭이 닫히거나 그 페이지가 사라지면 닫힌 탭의 페이지에 비디오를 더 이상 묻지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#852](https://github.com/ZigaoWang/zigzag/issues/852))
- 사이드바를 가린 상태에서 페이지 위로 꺼내도 떠 있는 미니 플레이어가 더 이상 사이드바를 가리지 않습니다. 사이드바가 나오면 미니 플레이어가 옆으로 비켜나고, 사이드바가 들어가면 원래 자리로 돌아갑니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#944](https://github.com/ZigaoWang/zigzag/issues/944))
- 선택한 파일이 있는, 아마도 업로드 중인 탭은 이제 보이지 않는 곳에서 잠자기 상태가 되어 다시 불러오며 업로드를 취소하는 대신 30분 동안 깨어 있습니다. 메모리가 부족하면 이전처럼 잠자기 상태가 됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#877](https://github.com/ZigaoWang/zigzag/issues/877))
- Zigzag 자체의 업데이트 피드와 광고 필터 목록을 이제 https로만 가져옵니다. 페이지는 전처럼 일반 http를 불러오고, Mac이나 네트워크의 서비스도 전처럼 작동합니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#809](https://github.com/ZigaoWang/zigzag/issues/809))
- 제자리에서 업데이트된 앱이 이제 폴더 목록에서 Zigzag를 다시 시작할 때까지 예전 아이콘이 아니라 새 아이콘으로 보이며, 아이콘 캐시가 가득 차면 가장 오래 사용하지 않은 아이콘부터 비웁니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#866](https://github.com/ZigaoWang/zigzag/issues/866))
- 헤더에 셀 수 없을 만큼 큰 크기가 적힌 그림은 이제 읽을 수 없는 다른 그림처럼 거부됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#828](https://github.com/ZigaoWang/zigzag/issues/828))
- Zigzag가 사이트를 위해 이 Mac의 앱을 호출할 때 앱의 응답은 이제 도착하는 대로 32MB에서, 헤더는 64KB에서 끊기므로, 보내기를 멈추지 않는 앱이 메모리를 가득 채울 수 없습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#822](https://github.com/ZigaoWang/zigzag/issues/822))
- PDF의 페이지 크기와 텍스트 위치를 이제 바이트 정렬과 상관없이 올바르게 읽으며, 크기나 상자가 절반에서 끝나는 응답은 절반만 쓰는 대신 거부합니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#834](https://github.com/ZigaoWang/zigzag/issues/834))
- Zigzag의 PDF 뷰어는 이제 동시에 열어 두는 PDF를 합쳐서 최대 1GB로 하고, 한 번에 두 개씩 엽니다. 그보다 많은 PDF는 WebKit 자체 뷰어에서 보입니다. PDF 하나는 여전히 512MB까지 가능합니다. 이전에는 전체 합계에 제한이 없고 여섯 개를 동시에 열 수 있어 메모리를 몇 GB씩 쓸 수 있었습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#826](https://github.com/ZigaoWang/zigzag/issues/826))
- 거대한 그림이나 이미지 하나가 있는 어두운 PDF 페이지가 더 이상 PDF 뷰어가 포기하고 WebKit 뷰어를 보여 줄 때까지 붙잡아 두지 않습니다. 사진을 찾는 작업은 제시간에 멈추고, 찾은 사진은 원래 색을 유지합니다. PDF의 사진 위치는 이제 최대 256페이지 분량만 기억하므로, 긴 PDF를 읽어도 메모리가 계속 늘지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#832](https://github.com/ZigaoWang/zigzag/issues/832))
- 텍스트가 32MB를 넘을 만큼 엄청나게 많은 PDF에서 찾기를 하면, 이제 검색할 때마다 전부 다시 메모리로 읽는 대신 아무것도 찾지 않습니다. 페이지는 그대로 표시되고 텍스트도 그대로 선택할 수 있습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#825](https://github.com/ZigaoWang/zigzag/issues/825))
- 수많은 중첩 복사본, 거대한 필터, 가장 큰 수에 가까운 크기 등으로 거대한 그림이 되도록 만든 SVG 아이콘이나 그림은 이제 그리기 전에 읽을 수 없는 다른 그림처럼 거부됩니다. 큰 지도와 Illustrator 파일을 포함한 일반 SVG는 전처럼 그려집니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#829](https://github.com/ZigaoWang/zigzag/issues/829))
- 방문 기록, 책갈피, 보관함은 이제 자체 스크립트만 실행하고 웹에서 아무것도 불러오지 않으므로, 여기에 표시되는 이름이 코드를 실행할 수 없습니다. 이 페이지의 텍스트는 이제 한곳에서 이스케이프되며, 작은따옴표도 포함됩니다. ([#864](https://github.com/ZigaoWang/zigzag/issues/864), [#880](https://github.com/ZigaoWang/zigzag/issues/880), [#881](https://github.com/ZigaoWang/zigzag/issues/881))
- 세션 쿠키와 탭의 sessionStorage가 이제 프로필마다 키체인의 키로 암호화되어 저장되므로, Zigzag 폴더를 복사해도 로그인 상태가 함께 복사되지 않습니다. 이전에 저장된 파일은 그대로 읽히고 다음 실행 때 암호화됩니다. 키체인을 읽을 수 없을 때는 파일을 그대로 두며, 읽을 수 있는 사본으로 바꾸지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#807](https://github.com/ZigaoWang/zigzag/issues/807))
- 확장 프로그램이 시작한 다운로드와 캡처한 이미지의 이름에 다른 다운로드와 같은 파일 이름 검사가 적용됩니다. 보이지 않는 문자와 글자 방향을 바꾸는 문자는 빠지고, 이름은 점이나 하이픈으로 시작할 수 없으며, 긴 이름은 바이트 크기로 잘라 항상 디스크에 저장될 수 있습니다. ([#813](https://github.com/ZigaoWang/zigzag/issues/813), [#814](https://github.com/ZigaoWang/zigzag/issues/814))
- 다른 탭이나 윈도우에서 클릭하거나 입력한 직후에, 또는 스크립트를 클릭이라고 Zigzag에 알려서 사이트가 알림이나 WebRTC 질문을 띄울 수 없습니다. 이제 질문은 그 페이지에서 직접 한 클릭이나 키 입력 뒤에만 나타납니다. ([#806](https://github.com/ZigaoWang/zigzag/issues/806))
- 사이트 아이콘은 이제 이름이 가리키는 주소를 확인해 정말 공개된 주소에서만 가져옵니다. 전에는 이름만 보고 판단해서, 페이지가 아이콘을 이 Mac이나 네트워크의 공유기, 프린터, NAS로 가리켜 Zigzag가 직접 요청을 보내게 할 수 있었습니다. 리디렉션도 같은 방식으로 확인합니다. Clash의 fake-IP 모드처럼 이름을 스스로 응답하는 프록시 뒤에서는 아이콘이 계속 프록시를 통해 옵니다. ([#803](https://github.com/ZigaoWang/zigzag/issues/803))
- 확장 프로그램의 ‘덮어쓰기’는 이제 그 확장 프로그램이 실제로 저장한 파일만 바꿉니다. 다운로드가 실패했거나 직접 그 파일을 만든 경우처럼 나중에 그 이름을 가진 파일은 바꾸지 않습니다. 대신 다운로드는 새 이름으로 옆에 저장됩니다. ([#815](https://github.com/ZigaoWang/zigzag/issues/815))
- 페이지의 어두운 모습이 처음부터 올바르게 보입니다. 전에는 탭의 첫 페이지가 주소 없는 설정으로 시작해서, 사이트 자체 수정(IMDb 등)이 어두운 페이지를 껐다 켤 때까지 빠져 있었고, 이미 어두워진 페이지는 나중에 온 수정을 받아들이지 않았습니다. ([#794](https://github.com/ZigaoWang/zigzag/issues/794))
- 웹사이트가 페이지 스크립트가 메시지를 보내는 핸들러 이름으로 Zigzag를 알아볼 수 없습니다. 각 이름은 Zigzag가 시작할 때 무작위로 정해지므로, 사이트가 `zigzagPageError`나 알고 있는 다른 이름을 찾아도 찾을 수 없습니다. ([#804](https://github.com/ZigaoWang/zigzag/issues/804))
- 스페이스가 하나도 없는 라이브러리 파일은 이제 읽을 수 없는 파일처럼 실행 시 메시지와 함께 따로 보관되며, 새 라이브러리로 덮어쓰지 않습니다. 이전에는 그 안의 즐겨찾기, 분할, 설정이 모두 바뀌었습니다. ([#841](https://github.com/ZigaoWang/zigzag/issues/841))
- Zigzag를 열 때 방문 기록 파일이 사용 중이어도 방문한 페이지가 종료 시 사라지지 않습니다. Zigzag가 파일을 계속 다시 시도해 열리면 저장하고, 계속 사용 중이면 한 번 알려 줍니다. 방문 기록 가져오기는 이제 모든 페이지를 추가하거나 아무것도 추가하지 않으며, 실패하면 알려 줍니다. ([#844](https://github.com/ZigaoWang/zigzag/issues/844), [#845](https://github.com/ZigaoWang/zigzag/issues/845))
- 종료 시트는 이제 일시 정지되어 다음 실행 후 돌아오는 다운로드만 세고, 페이지가 직접 만든 파일이나 비공개 윈도우의 다운로드처럼 취소될 다운로드가 있으면 분명히 알려 줍니다. 다운로드 목록도 Zigzag가 끝나기 전에 디스크에 저장됩니다. ([#846](https://github.com/ZigaoWang/zigzag/issues/846), [#869](https://github.com/ZigaoWang/zigzag/issues/869))
- 가져오는 중에 가져오기를 중지하거나 가져오기 윈도우를 닫으면 이제 먼저 확인하며 이미 가져온 내용을 알려 줍니다. ‘가져온 항목 유지’는 요약을 화면에 남기고, ‘실행 취소’는 그때까지 가져온 스페이스, 책갈피, 암호, 방문 기록, 로그인 상태를 이후에 변경되지 않은 경우에만 되돌립니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#872](https://github.com/ZigaoWang/zigzag/issues/872))
- 책갈피, 다운로드 및 다운로드 규칙이 이제 더 새로운 Zigzag가 쓴 파일이나 읽을 수 없는 파일을 알아챕니다. 더 새로운 파일은 그대로 두고 덮어쓰지 않으며, 읽을 수 없는 파일은 옆에 보관하고, 목록이 그냥 비어 있는 채로 시작하는 대신 알림으로 알려 줍니다. ([#840](https://github.com/ZigaoWang/zigzag/issues/840))
- 화면 가장자리에서 꺼내는 사이드바의 페이지 때문에 Zigzag를 다시 시작할 때까지 브라우저 페이지가 비고 어떤 탭도 키보드를 받지 못하는 일이 더 이상 없습니다. 접히는 도중에 끊긴 페이지도 이제 항상 탭으로 돌아갑니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#798](https://github.com/ZigaoWang/zigzag/issues/798))
- 화면 가장자리에서 꺼낸 사이드바의 페이지를 클릭한 뒤 포인터를 치우면, 브라우저 창이 앞으로 오는 대신 쓰던 앱으로 키보드가 돌아갑니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#799](https://github.com/ZigaoWang/zigzag/issues/799))
- ⌘L를 누르면 주소가 보이는 자리에서 선택된 채로 편집이 열립니다. 페이지 위 막대나 사이드바에서 열립니다. 사이드바를 가리고 페이지 위 막대도 없을 때는 이제 창 가운데의 명령 막대 대신 지금 있는 분할된 페이지 위 막대, 또는 페이지 맨 위 막대의 주소가 있을 자리에서 열립니다. ([#733](https://github.com/ZigaoWang/zigzag/issues/733))
- 찾기에서 일치하는 항목이 많이 보이는 동안 PDF를 스크롤해도 부드럽습니다. 이전에는 화면에 들어오는 페이지마다 문서의 모든 일치 항목을 뒤져 자기 것을 찾았습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#776](https://github.com/ZigaoWang/zigzag/pull/776))
- 고정된 페이지가 많아도 사이트 아이콘이 들어오는 동안 사이드바가 느려지지 않습니다. 이전에는 고정된 행마다 아이콘이 들어올 때마다 자기 것인지 보려고 라이브러리 전체를 다시 찾아봤습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#777](https://github.com/ZigaoWang/zigzag/pull/777))
- 모든 페이지와 탭에서 일어나는, 사이트가 무엇을 할 수 있는지 확인하는 일이 더 이상 매번 저장된 사이트 권한을 모두 다시 훑지 않아, 저장된 답과 탭이 많을 때 메인 스레드에서 걸리는 시간이 줄었습니다. 권한이 바뀐 뒤에만 다시 모읍니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#778](https://github.com/ZigaoWang/zigzag/pull/778))
- 앱이 수백 개 든 폴더를 탭에서 열어 둘러봐도 모든 아이콘을 계속 다시 그리지 않습니다. 아이콘이 400개가 되면 전부 버리는 대신 새 아이콘 하나마다 하나만 내보냅니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#779](https://github.com/ZigaoWang/zigzag/pull/779))
- 방문 기록 페이지에서 사이트의 모든 페이지를 제거하는 일이, 그 사이트를 수천 번 방문했어도 빨라졌습니다. 이전에는 페이지를 하나씩 삭제해서 한동안 응답하지 않을 수 있었습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#780](https://github.com/ZigaoWang/zigzag/pull/780))
- 명령 막대를 끌어 옮길 때 더 잘 따라옵니다. 이전에는 목록이 같은 공간을 유지할 때도 끄는 동안 마우스가 움직일 때마다 탭, 북마크, 방문 기록의 순위를 다시 매겼습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#782](https://github.com/ZigaoWang/zigzag/pull/782))
- Zigzag를 연 뒤 첫 저장에서 각 탭의 뒤로 및 앞으로 기록을 디스크에 다시 쓰지 않습니다. 이전에는 바뀐 것이 없어도 모두 다시 써서, 탭을 많이 열어 두면 첫 저장에서 불필요한 일을 많이 했습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#783](https://github.com/ZigaoWang/zigzag/pull/783))
- 아주 긴 페이지를 번역할 때 진행될수록 느려지지 않습니다. 이전에는 텍스트를 처리하는 매 회차마다 아직 기다리는 모든 부분을 다시 살펴서, 긴 페이지의 뒤쪽 회차일수록 점점 오래 걸렸습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#781](https://github.com/ZigaoWang/zigzag/pull/781))
- Zigzag Mini나 설치한 앱의 창에서 연 PDF가 이제 탭에서처럼 Zigzag의 PDF 뷰어로 표시되며, 막대, 찾기, 확대/축소, 어두운 페이지도 탭과 같습니다. 이전에는 이미 PDF를 보여 주던 탭을 옮긴 경우가 아니면 WebKit 자체 뷰어로 표시됐습니다. ([#901](https://github.com/ZigaoWang/zigzag/issues/901))
- Zigzag가 사이트를 위해 이 Mac의 앱을 호출할 때 쿠키는 그 쿠키의 경로와 그 아래에만 보냅니다. /a용 쿠키는 /a와 /a/b로 가고, 이제 /abc로는 가지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#821](https://github.com/ZigaoWang/zigzag/issues/821))
- AI 앱이 페이지에서 받는 내용은 이제 답변의 텍스트뿐 아니라 데이터에서도 사이트가 쓴 내용으로 표시됩니다. 그래서 데이터를 읽는 앱도 페이지의 말을 지시로 받아들이지 않아야 한다는 것을 압니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#819](https://github.com/ZigaoWang/zigzag/issues/819))
- 이 Zigzag에 zigzag 명령어가 없을 때, 명령어 도구 설치…가 이제 사용 중인 언어로 알려 줍니다. 이전에는 그 한 문장만 영어로 남아 있었습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#878](https://github.com/ZigaoWang/zigzag/issues/878))
- 읽는 도중 페이지가 바뀔 때(사이트가 다른 페이지로 보낼 때 등) 읽기 도우미가 엉뚱한 글을 보여 주지 않습니다. 이제 요청한 페이지에 아직 있을 때만 열립니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#850](https://github.com/ZigaoWang/zigzag/issues/850))
- 쿠키를 지울 때 임시 저장한 글이나 오프라인 사본 같은 사이트의 저장된 데이터도 삭제되며 실행 취소할 수 없다고 이제 알려 줍니다. 버튼 이름은 '쿠키 및 저장된 데이터 지우기'입니다. 이전에는 로그아웃된다고만 했습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#870](https://github.com/ZigaoWang/zigzag/issues/870))
- 다른 Mac에서 바꾼 즐겨찾기 분할의 레이아웃이 이제 여기에도 반영됩니다. 분할의 페이지는 같지만 비율, 방향 또는 타일 배치가 다른 두 Mac이 더 이상 각자 자기 레이아웃을 유지한 채 서로 되돌려 보내지 않습니다. ([#847](https://github.com/ZigaoWang/zigzag/issues/847))
- 스페이스에 고정한 분할도 마찬가지로, 다른 Mac에서 바꾼 레이아웃이 되돌려 보내지지 않고 이 Mac에 도착합니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#914](https://github.com/ZigaoWang/zigzag/issues/914))
- 옮겨졌거나 삭제되었거나 시작되지 않는 설치된 앱에서 열기를 누르면 아무 일도 일어나지 않는 대신 다시 설치 및 Finder에서 보기와 함께 그 사실을 알려 줍니다. 설치된 앱의 작은 앱은 이제 코드 서명이 확인된 Zigzag에서만 열립니다. ([#875](https://github.com/ZigaoWang/zigzag/issues/875), [#835](https://github.com/ZigaoWang/zigzag/issues/835))
- WebKit 업데이트로 Zigzag가 쓰는 비공개 스위치가 사라져도 'WebRTC로부터 IP 주소 보호'가 몰래 꺼지지 않습니다. 보호를 켜 두었다면 WebRTC는 모든 사이트에서 계속 차단되고, 설정 › 개인정보 보호에 스위치가 사라졌다고 표시되며 거기서 보호를 끌 수 있습니다. 보호가 꺼져 있으면 페이지는 전처럼 WebRTC를 씁니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#812](https://github.com/ZigaoWang/zigzag/issues/812))
- 신뢰하도록 선택한 로컬 서버의 인증서는 이제 신뢰한 프로필에서만 유효하므로, 다른 프로필의 경고까지 사라지지 않습니다. 전에 신뢰한 서버는 지금 있는 모든 프로필에서 계속 신뢰됩니다. 개발자 모드는 이제 이 Mac의 페이지에 대해서만 로컬 서버의 인증서를 받아들이고, 목록에 있는 다른 곳의 사이트에 대해서는 받아들이지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#810](https://github.com/ZigaoWang/zigzag/issues/810), [#811](https://github.com/ZigaoWang/zigzag/issues/811))
- 사이트 권한과 기억한 클라이언트 인증서가 이제 답한 프로필에 속합니다. 한 프로필에서 카메라, 마이크, 위치, 알림, 팝업, 다운로드, 앱, 인증서에 대해 한 답은 다른 프로필에서는 적용되지 않으며, 권한 재설정과 모두 재설정…은 그 프로필의 답만 지웁니다. 전에 한 답은 지금 있는 모든 프로필에 남아 있으므로 어떤 사이트도 다시 묻지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#802](https://github.com/ZigaoWang/zigzag/issues/802))
- 설정 › 검색 › 사이트 편집의 검색 주소 칸에 나오는 검색 예시가 이제 사용하는 언어로 표시됩니다. 아래 예시는 지어낸 검색 대신 ‘검색어’ 표시를 보여 주고, `?s=`처럼 검색어를 지운 채 붙여넣은 주소도 이제 됩니다. 비워진 부분이 검색어가 들어갈 자리입니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#792](https://github.com/ZigaoWang/zigzag/issues/792))
- 주소창 자동 완성이 'Tab 키로 검색' 키워드일 때 Tab을 누르면 이제 키워드를 끝까지 입력했을 때처럼 그 사이트 검색으로 들어갑니다. 전에는 단어만 채워졌습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#790](https://github.com/ZigaoWang/zigzag/issues/790))
- 다른 앱에서 연 링크가 Zigzag Mini로 열릴 때 이제 사이트 규칙을 따릅니다. Mini는 메인 창에 보이는 스페이스가 아니라 규칙의 스페이스에서, 그 스페이스의 프로필과 로그인으로 열립니다. Mini 안에서 클릭한 링크는 여전히 그 자리에 머뭅니다. [kzbt](https://github.com/kzbt) 님께 감사드립니다. ([#884](https://github.com/ZigaoWang/zigzag/issues/884))
- ZeroOmega 같은 확장 프로그램의 프록시를 거쳐 페이지를 열 때도 이제 사이트 아이콘이 로드됩니다. Zigzag는 페이지와 같은 프록시로 아이콘을 가져오며, 주소 확인은 전과 같습니다. [chiimagnus](https://github.com/chiimagnus) 님께 감사드립니다. ([#789](https://github.com/ZigaoWang/zigzag/issues/789))
- 주소창이 입력한 내용을 Tab으로 검색하는 사이트의 키워드나 yandex.com 같은 주소로 자동 완성하면, 이제 검색과 사이트 이름이 표시되고 Tab을 누르면 끝까지 입력했을 때처럼 그 사이트 검색으로 들어갑니다. 전에는 Tab이 단어만 채웠습니다. →와 End는 여전히 자동 완성만 받아들입니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#790](https://github.com/ZigaoWang/zigzag/issues/790))
- 창을 닫을 때 떠 있던 탭 미리보기가 더 이상 Zigzag를 계속 깨우거나 백그라운드에서 그 탭을 계속 찍지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#851](https://github.com/ZigaoWang/zigzag/issues/851))
- 팝업, 설치된 앱의 창, Zigzag Mini를 닫을 때 페이지에 잃을 수 있는 변경 사항이 있으면 이제 탭을 닫을 때처럼 '이 페이지를 떠나겠습니까?'라고 묻고, '머무르기'를 누르면 창이 그대로 열려 있습니다. 종료할 때도 팝업의 페이지에 묻습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#871](https://github.com/ZigaoWang/zigzag/issues/871))
- '복원…'이 데이터의 일부만 되돌릴 수 있을 때, 이제 Zigzag는 성공한 것처럼 굴지 않고 실행할 때 그렇다고 알려 주며, 이전 데이터의 백업은 그대로 남습니다. 디스크가 가득 찬 경우처럼 복원을 시작할 수 없을 때는 그렇다고 알리고 다시 시작하지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#837](https://github.com/ZigaoWang/zigzag/issues/837))
- 팝업의 인증서 경고에도 이제 탭에서처럼 작동하는 '그래도 이 사이트 방문하기'가 있습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#856](https://github.com/ZigaoWang/zigzag/issues/856))
- '앱으로 설치'는 이제 앱의 매니페스트와 아이콘을 사이트 아이콘을 가져올 수 있는 곳에서만 가져오므로, 웹의 페이지가 이를 이 Mac이나 네트워크의 기기로 가리킬 수 없습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#886](https://github.com/ZigaoWang/zigzag/issues/886))
- 프로필을 제거하면 이제 Zigzag가 업데이트용으로 보관하는 백업에서도 지워집니다. 그중 하나를 변경할 수 없으면 제거가 보류되고 다음 실행 때 다시 시도합니다. 이전에는 프로필의 페이지와 방문 기록이 그 백업에 남을 수 있었습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#842](https://github.com/ZigaoWang/zigzag/issues/842))
- Safari 내보내기 zip에서 가져올 때 더 이상 별도의 압축 해제 도구를 쓰지 않습니다. Zigzag가 직접 풀고, 링크나 폴더 밖의 파일, 또는 내보내기보다 훨씬 많은 내용을 담은 zip은 거부하므로 잘못된 zip이 디스크를 채우거나 다른 곳의 파일을 읽을 수 없습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#824](https://github.com/ZigaoWang/zigzag/issues/824))
- 손상된 항목이 있는 Zigzag 백업을 복원하면 이제 나머지는 모두 돌아오고 일부 항목을 건너뛰었다고 알려 줍니다. 이전에는 잘못된 항목 하나 때문에 백업 전체를 읽을 수 없었습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#838](https://github.com/ZigaoWang/zigzag/issues/838))
- 요소 캡처가 이제 전체 페이지처럼 요소를 화면 40개 분량까지로 제한하므로, 거대한 요소가 있는 페이지가 Zigzag를 멈추게 하거나 메모리를 다 쓰게 할 수 없습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#827](https://github.com/ZigaoWang/zigzag/issues/827))
- 개인 정보 보호 창에서 연 방문 기록이 이제 북마크, 보관함, 설정처럼 일반 창에서 열립니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#859](https://github.com/ZigaoWang/zigzag/issues/859))
- 방문 기록, 북마크, 보관함 페이지에서 %TITLE% 같은 자리 표시자가 들어간 이름이나 레이블이 이제 쓴 그대로 표시됩니다. 이전에는 Zigzag가 그 자리에 페이지 일부를 넣을 수 있었습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#907](https://github.com/ZigaoWang/zigzag/issues/907))
- 백업을 복원할 때 스페이스 사진과 아이콘을 이제 사이트 아이콘처럼 샌드박스된 이미지 도우미에서 읽으며, Zigzag 자체에서는 읽지 않습니다. 도우미가 읽지 않는 사진은 빠지고, 가져오기 윈도우에 일부 항목을 건너뛰었다고 표시됩니다. 백업 하나에서 복원되는 것은 각 32MB 이하의 스페이스 사진 500개와 각 1MB 이하의 아이콘 5,000개까지입니다. ([#823](https://github.com/ZigaoWang/zigzag/issues/823))
- 512MB가 넘는 .xpi 파일은 이제 .crx 파일처럼 읽기 전에 거부되며, 확장 프로그램을 설치할 때 패키지 전체의 추가 사본을 메모리에 두거나 안의 파일이 주장하는 크기를 압축을 풀기 전에 미리 잡아 두지 않습니다. ([#831](https://github.com/ZigaoWang/zigzag/issues/831))
- 전체 화면에서 나온 뒤 페이지가 스스로 다시 전체 화면으로 돌아가거나 계속 전환할 수 없습니다. Chrome과 Safari처럼 클릭이나 키 입력 한 번에 전체 화면은 한 번만 됩니다. ([#943](https://github.com/ZigaoWang/zigzag/issues/943))
- 복원한 백업이나 동기화로 고정한 폴더가 수천 단계로 중첩되어 있어도 Zigzag가 시작할 때, 동기화를 켤 때, 동기화할 때, 사이드바에서 드래그할 때, 데이터를 내보낼 때 더 이상 충돌하거나 멈추지 않습니다. 그만큼 깊이 중첩된 북마크 폴더도 열고 내보낼 수 있습니다. ([#941](https://github.com/ZigaoWang/zigzag/issues/941))
- 전체 화면(⌃⌘F) 윈도우에서 Reddit 메뉴처럼 사이트 자체 메뉴를 Esc로 닫을 때 이제 윈도우가 전체 화면에서 함께 나가지 않습니다. Safari와 Chrome과 같습니다. 화면을 채운 비디오나 페이지는 여전히 Esc로 끝납니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#942](https://github.com/ZigaoWang/zigzag/issues/942))
- 60Hz보다 빠른 디스플레이에서, 160Hz 디스플레이의 YouTube 동영상 페이지처럼 디스플레이의 최대 주사율로 그리면서도 클릭에 늦게 반응하는 페이지는 이제 몇 번 클릭하거나 키를 누르면 60fps 근처로 붙잡아 두어 재생, 일시정지, 타임라인이 바로 반응합니다. 이전에는 Zigzag가 페이지를 얼마나 자주 그리는지로만 판단해서, 이런 페이지는 느리게 보이지 않았습니다. 붙잡아도 더 빨리 반응하지 않는 페이지는 최대 주사율로 돌아갑니다. 제보해 주신 [Dream-zhc](https://github.com/Dream-zhc) 님께 감사드립니다. ([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- Arc에서 가져올 때 방문 기록을 읽지 못하면 이제 그렇게 알려 주고 다시 시도할 수 있습니다. 전에는 방문 기록을 하나도 가져오지 않고 아무 말도 하지 않았습니다.
- iCloud 저장 공간이 가득 차면 이제 설정에 계속 그렇게 표시됩니다. 전에는 ‘iCloud에 연결할 수 없습니다’로 바뀔 수 있어 저장 공간 대신 연결을 확인하게 되었습니다.
- 화면 가장자리에서 꺼내는 사이드바에서, 비디오가 PIP 모드로 재생 중인 탭은 이제 그 페이지가 사이드바 옆으로 나오지 않습니다. 이전에는 그쪽으로 옮기면 페이지와 떠 있는 비디오가 모두 망가져, 둘 다 닫았다가 다시 열어야 했습니다. 제보해 주신 [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#985](https://github.com/ZigaoWang/zigzag/issues/985))
- 화면 가장자리에서 꺼낸 사이드바를 Esc로 닫거나 카드 옆을 클릭해 닫으면, 브라우저 창이 앞으로 오는 대신 패널이 나오기 전에 쓰던 앱으로 키보드가 돌아갑니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#988](https://github.com/ZigaoWang/zigzag/issues/988))
- ‘핀치하여 모든 탭 보기’가 켜져 있을 때 지도 위의 검색 필드처럼 핀치를 쓰지 않는 페이지 부분에서 핀치 인하면 이제 모든 탭이 열립니다. 핀치로 확대/축소하는 지도에서는 여전히 핀치가 지도에 남습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#986](https://github.com/ZigaoWang/zigzag/issues/986))
- 화면 가장자리에서 꺼낸 사이드바 옆의 페이지를 클릭한 뒤 ⌘T를 누르면, 브라우저 윈도우가 자기 명령 막대와 함께 앞으로 오는 대신 사이드바에서 ⌘T를 누를 때처럼 화면 위에 명령 막대가 열립니다. 페이지는 다시 접힙니다. 제보해 주신 [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#991](https://github.com/ZigaoWang/zigzag/issues/991))
- ‘Zigzag Mini에서 섹션 열기’가 이제 고른 부분만 보여 주고 주변의 페이지는 보여 주지 않으며, 페이지가 그 부분을 옮기거나 스스로 스크롤해도 계속 보이게 둡니다. 윈도우보다 긴 부분은 맨 위부터 보입니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#784](https://github.com/ZigaoWang/zigzag/issues/784))
- 프로필의 보안 DNS 서버에 연결할 수 없을 때 페이지가 약 30초가 아니라 몇 초 만에 실패하고, 오류 페이지가 이를 알리며 서버 이름과 설정 › 네트워크를 안내합니다. ([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 설정 › 네트워크에서 또는 확장 프로그램이 프록시를 설정한 경우, Zigzag가 자체 뷰어에서 여는 PDF도 이제 그 프록시를 통해 가져오며, 프로필의 수동 프록시나 이를 제어하는 확장 프로그램의 프록시는 검색 제안, 라이브 폴더, 알림 이미지, 사이트 검색 설명, 확장 프로그램 설치에도 적용되어 실제 주소로 나가지 않습니다. ([#996](https://github.com/ZigaoWang/zigzag/issues/996))
- 설정 › 단축키에 책갈피 › 페이지를 책갈피에 추가…가 표시되어 단축키를 지정할 수 있습니다. 기본 단축키가 없어 지금까지는 단축키가 생기기 전까지 목록에 나오지 않았습니다. ([#1001](https://github.com/ZigaoWang/zigzag/issues/1001))
- PDF를 스크롤하다 멈춘 위치에 따라 페이지 일부가 흐릿한 채 깜박이던 문제가 해결되었습니다. 스크롤을 멈추면 화면에 보이는 부분이 모두 선명하게 표시됩니다. ([#1003](https://github.com/ZigaoWang/zigzag/issues/1003))
- 터치스크린에서 사이드바의 행을 길게 누르면 메뉴가 손가락 아래가 아니라 옆에 열리고, 손가락을 메뉴에서 멀어지게 움직이면 메뉴가 닫히고 행이 드래그됩니다. 메뉴 위를 지나간 뒤에도 마찬가지입니다. 이전에는 메뉴가 나타나면 순서를 바꾸려고 아래로 움직인 손가락이 메뉴에 올라가 행을 드래그할 수 없었습니다. ([#1004](https://github.com/ZigaoWang/zigzag/issues/1004))
- 사이드바를 아이콘으로 접은 상태에서 다른 스페이스로 스와이프할 때, 손을 떼면 즐겨찾기 아래 아이콘이 움직이던 문제를 고쳤습니다. 각 스페이스가 즐겨찾기 아래의 선과 간격을 멈출 자리 그대로 들어옵니다. ([#1005](https://github.com/ZigaoWang/zigzag/issues/1005))
- 1.0 이전에 추가한 Raindrop.io의 팝업이 더 이상 빈 흰색 패널로 열리지 않습니다. 그때 추가한 확장 프로그램은 이제 Chrome과 같은 주소에서 서버에 접속하므로, Chrome 버전에만 응답하는 서버도 응답합니다. ([#1011](https://github.com/ZigaoWang/zigzag/issues/1011))
- 사이드바의 즐겨찾기와 목록, 그리고 일부 패널과 시트에서 표준 스크롤 막대 대신 Zigzag의 얇은 스크롤 막대를 사용합니다. ([#1007](https://github.com/ZigaoWang/zigzag/issues/1007))
- 화면 가장자리에서 나오는 사이드바를 켠 상태에서, 열려 있지 않은 고정된 탭에 머무르면 이제 잠자는 탭처럼 페이지를 로드하지 않고 그 카드가 사이드바 옆에 나옵니다. 카드를 클릭하면 그 자리에서 페이지가 로드되고, ‘Zigzag에서 열기’는 브라우저에서 고정된 탭을 엽니다. 닫아도 탭은 그대로입니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#1014](https://github.com/ZigaoWang/zigzag/issues/1014))
- 전체 화면에서 Reddit의 미리보기 패널을 닫을 때처럼 페이지가 Esc를 사용하면 더 이상 전체 화면이 끝나지 않습니다. 페이지의 응답이 키를 뗀 뒤에 도착할 수 있었고, 브라우저는 이를 일반 Esc로 처리했습니다. ([#1013](https://github.com/ZigaoWang/zigzag/issues/1013))
- 화면 가장자리에서 나오는 사이드바를 켰을 때, 사이드바 옆에 나온 페이지가 영상의 복귀 요청이나 나가기 확인 등을 이유로 Zigzag와 브라우저 창을 스스로 앞으로 가져오지 않습니다. 클릭이나 직접 고른 동작만 앞으로 가져옵니다. ([#1015](https://github.com/ZigaoWang/zigzag/issues/1015))
- 화면 가장자리에서 나오는 사이드바를 켠 상태에서, 사이드바 옆에 나와 있는 페이지의 탭을 닫으면 이제 페이지가 접힙니다. 탭이 닫히는 행에 머물러도 더 이상 페이지가 나오지 않습니다. 이전에는 닫힌 탭이 잠자는 상태로 표시된 채 남아 있었습니다. ([#1012](https://github.com/ZigaoWang/zigzag/issues/1012))
- YouTube나 Instagram 같은 동영상 페이지에서 클릭이 사라지거나 클릭 후 동영상이 잠깐 멈추지 않습니다. Zigzag가 무거운 페이지의 프레임 속도를 낮출 때 페이지를 잠깐 숨겼고, 그 때문에 동영상이 일시 정지되고 클릭이 사라졌습니다. 이제 동영상을 재생 중인 페이지는 동영상이 멈추거나, 탭을 떠나거나, 페이지를 새로 고칠 때만 프레임 속도가 바뀝니다. 페이지에 삽입된 동영상도 마찬가지입니다. ([#1019](https://github.com/ZigaoWang/zigzag/issues/1019))
- 고정됨이나 즐겨찾기에 있는 Split View의 메뉴에서 이제 각 항목이 클릭한 페이지에 적용됩니다. ‘Split View에서 제거’는 그 페이지를 빼내고(이전에는 첫 페이지였습니다), ‘이름 변경’, ‘아이콘 변경’, ‘탭 음소거’를 페이지마다 쓸 수 있습니다. 즐겨찾기의 메뉴에도 ‘Split View에서 제거’와 ‘고정된 탭으로 이동’이 생겼고, ‘탭 분리’는 어디서나 단축키를 표시합니다. 타일의 한 페이지를 가운데 버튼으로 클릭하면 그 페이지만 로드 해제됩니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 즐겨찾기에 있을 때 이제 메뉴 막대처럼 명령 막대에서도 ‘탭으로 이동’을 쓸 수 있습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- ‘스페이스로 이동’이 이제 탭의 메뉴에서도 고정된 탭의 메뉴와 같은 이름으로 같은 자리에 있습니다. ‘다음으로 이동’ 하위 메뉴는 없어졌고, ‘탭을 새로운 윈도우로 이동’과 ‘Zigzag Mini에서 열기’는 탭의 메뉴에 바로 있습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- Split View에 있을 때 이제 명령 막대도 메뉴 막대처럼 ‘Split View 고정’과 ‘Split View 고정 해제’라고 표시합니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 이제 ⌘Z로 ‘위아래로 쌓기’와 ‘좌우로 나란히’, ‘고정된 탭에서 분리’와 ‘즐겨찾기에서 분리’를 실행 취소할 수 있습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 고정된 탭 타일 옆에 연 탭이 이제 사이드바에서 자기 행을 유지합니다. 이전에는 Split View가 끝날 때까지 목록에서 사라졌습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 즐겨찾기나 고정된 탭 타일에 있는 Split View에 이제 행에서처럼 페이지마다 ×가 있습니다. 페이지를 가리키면 그 페이지의 ×가 나타나고 그 페이지만 언로드합니다. 이전에는 모든 페이지를 언로드했습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 사이드바를 아이콘으로 접었을 때, 즐겨찾기나 고정된 탭 타일에 있는 Split View가 탭의 Split View처럼 페이지를 위아래로 쌓아 보여 줍니다. 페이지를 타일 위로 드래그하면 페이지가 들어갈 위쪽이나 아래쪽 부분이 강조됩니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 여러 행을 한꺼번에 즐겨찾기에 놓은 것을 ⌘Z 한 번으로 실행 취소할 수 있습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 고정된 탭이나 즐겨찾기를 제거한 뒤 ⌘Z를 누르면 이제 열려 있던 페이지도 그대로 다시 열립니다. 이전에는 고정된 탭이나 즐겨찾기가 페이지가 닫힌 채로 돌아왔습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 다른 프로필의 스페이스에 있는 탭, 고정된 탭 또는 즐겨찾기의 가운데에 페이지를 놓으면 이제 ‘스페이스로 이동’처럼 먼저 묻습니다. 페이지가 그곳에서 다시 로드되기 때문입니다. 이전에는 묻지 않고 이동했습니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- ‘파일 › 데이터 내보내기…’의 책갈피 파일에 이제 다른 브라우저가 열 수 없는 페이지는 넣지 않습니다. 설정, 방문 기록 같은 Zigzag 자체 페이지와 고정된 새로운 탭입니다. ([#1009](https://github.com/ZigaoWang/zigzag/issues/1009))
- 터치스크린에서 북마크 막대의 북마크와 주소 안의 확장 프로그램 버튼이 이제 길게 누른 사이드바 행처럼 동작합니다. 들어 올려지고, 메뉴가 손가락 옆에 열리며, 메뉴에서 멀어지게 움직이면 드래그되고, 메뉴 위로 손가락을 밀어 항목을 고를 수 있습니다. 이전에는 북마크를 터치로 드래그할 수 없었고 손가락 아래에 다른 메뉴가 열렸으며, 확장 프로그램 버튼의 메뉴는 열리지 않았습니다. ([#1006](https://github.com/ZigaoWang/zigzag/issues/1006))
- 잠자기에서 깨어나는 탭, 다시 열린 뒤 돌아오는 탭, 방금 연 탭이 로드되는 동안 하얀 빈 페이지를 보여 주지 않습니다. 페이지가 그려질 때까지 마지막 그림이 그대로 남고, 그림이 없으면 라이트든 다크든 스페이스의 색이 보입니다. 비공개 연결이 아니거나 사이트가 너무 오래 응답하지 않는 등 로드할 수 없는 페이지도 이제 스페이스의 색 위에 Zigzag다운 모습으로 나타나며, 버튼은 전과 같습니다. ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))
- 사이드바의 새로운 탭, 빈 주소, 다른 스페이스의 점이 어떤 스페이스 색에서도 더 잘 보입니다. ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))
- Instagram에서 피드에서 연 릴스의 일시 정지와 재생이 클릭보다 늦게 반응하지 않습니다. 동영상을 일시 정지하면 Zigzag가 페이지의 프레임 속도를 바꿀 수 있었고, 이를 위해 페이지를 잠깐 숨기는 순간이 다시 클릭하는 때와 겹쳤습니다. 이제 동영상이나 소리가 재생된 페이지는 페이지에서 동영상이 어디에 있든, 탭을 떠나거나 페이지를 새로 고칠 때까지 프레임 속도를 유지합니다. ([#1019](https://github.com/ZigaoWang/zigzag/issues/1019))
- ‘Zigzag Mini에서 섹션 열기’가 이제 고른 부분만 페이지에서와 같은 배치로 보여 줍니다. Mini를 확대, 축소하거나 크기를 바꿔도 모양은 그대로이고, 스크롤은 그 부분 안에서만 되며, 사이드바의 일부도 고를 수 있습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#998](https://github.com/ZigaoWang/zigzag/issues/998))
- 사이드바를 아이콘으로 접었을 때, 페이지 위로 넓어진 열 옆에서 이제 페이지가 항상 잘려 보입니다. 탭을 클릭하거나 스페이스 사이를 쓸어 넘긴 뒤에도 마찬가지입니다. 열이 다시 접힌 뒤 클릭한 탭의 ×가 페이지 위에 남지도 않습니다. 그곳의 Split View는 페이지마다 아이콘과 함께 한 줄씩 보여 줍니다. 아직 로드 중이거나 로드할 수 없는 페이지 위에서는 열에 얇은 테두리와 부드러운 그림자가 생기고, 개발자 모드 막대가 페이지 위에 있을 때도 윈도우 버튼이 열에 그대로 있습니다. ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 사이드바를 아이콘으로 접었을 때, 가장자리 클릭이나 메뉴, 스크롤이 끝난 것을 Zigzag가 알지 못한 경우에도 포인터가 떠난 뒤 열이 페이지 위에 넓어진 채 남거나 더 이상 넓어지지 않는 일이 없어졌습니다. 포인터가 없는 곳이 강조된 채 남지도 않습니다. ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 사이드바에서 지금 보고 있는 페이지만 선택된 것처럼 보입니다. 로드만 된 즐겨찾기와 고정된 탭은 이제 어디서나 똑같이 은은한 색이며, 어떤 색에서든 유리에서든 선택된 카드보다 훨씬 차분합니다. 전에는 거의 똑같아 보였습니다. ([#1028](https://github.com/ZigaoWang/zigzag/issues/1028))
- 음량 표시기가 있는 녹음 페이지처럼 마이크나 카메라만 사용하는 페이지에서, 아무것도 재생하지 않는데 '지금 재생 중' 카드가 가끔 나타나던 문제가 없어졌습니다. ([#1041](https://github.com/ZigaoWang/zigzag/issues/1041))
- 화면 가장자리에서 나오는 사이드바에서, 비디오가 PIP 모드로 재생 중인 탭에 머물면 이제 잠자는 탭처럼 그 카드가 나오고 비디오는 계속 재생됩니다. 전에는 아무것도 나오지 않았습니다. 카드를 클릭하면 PIP 모드가 끝난 뒤 페이지가 그 자리에 나옵니다. 접히면 페이지는 탭으로 돌아가고 PIP 모드를 다시 시작할 수 있습니다. 전체 화면 페이지는 계속 브라우저 창에 남습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#1017](https://github.com/ZigaoWang/zigzag/issues/1017))
- 화면 가장자리에서 나오는 사이드바에서, 고정된 탭이나 즐겨찾기 타일의 ×와 가운데 클릭이 이제 창의 사이드바에서처럼 그 페이지를 닫습니다. 전에는 아무 일도 일어나지 않았습니다. 제보해 주신 [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#1031](https://github.com/ZigaoWang/zigzag/issues/1031))
- 화면 가장자리에서 나오는 사이드바에서, 백그라운드에서 열고 아직 보지 않은 탭에 머물러도 이제 YouTube 등의 비디오가 시작되지 않습니다. 대신 그 카드가 나오고, 카드를 클릭하면 페이지가 나옵니다. 제보해 주신 [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#1032](https://github.com/ZigaoWang/zigzag/issues/1032))
- 사이트가 파일 크기를 알려 주지 않아도 다운로드 패널이 끝날 때까지 0바이트에 머물지 않고 받은 양을 계속 보여 주며, 이런 다운로드도 일시 정지할 수 있습니다. [danmdominguez](https://github.com/danmdominguez) 님께 감사드립니다. ([#1040](https://github.com/ZigaoWang/zigzag/issues/1040))
- 'Dock 아이콘이 스페이스를 따름'을 켜면 다운로드가 끝난 뒤에도 아이콘이 기본 아이콘으로 돌아가지 않고 스페이스의 색을 유지하며, 여러 윈도우가 다시 열릴 때는 맨 앞 윈도우의 색으로 시작합니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#1034](https://github.com/ZigaoWang/zigzag/issues/1034))
- 잠자기에서 깨어났거나, 다시 열린 뒤 돌아왔거나, 복제한 탭에서 Reddit의 뒤로 및 앞으로 이동이 이동한 페이지를 보여 줍니다. 전에는 주소만 바뀌고 다시 불러올 때까지 이전 페이지가 남아 있었습니다. macOS가 이런 페이지에 이동을 알리지 않기 때문입니다. 이제 페이지가 1초 안에 아무것도 그리지 않으면 Zigzag가 페이지를 불러오며, 방문 기록은 그대로 유지됩니다. ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- 탭에 엉뚱한 페이지의 이름이 남지 않습니다. 같은 사이트의 페이지 사이를 스와이프하면 떠날 때의 이름이 그대로 남을 수 있었고, 제목이 없는 페이지에는 이전 페이지의 이름이 남았습니다. 이제 그 페이지의 이름이나 파일 또는 사이트 이름이 표시됩니다. ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- 즐겨찾기가 없는 스페이스에서 사이드바의 탭을 드래그해도 더 이상 깜박이지 않습니다. 고정된 타일의 가장자리 근처나 주소 바로 아래에서 첫 즐겨찾기 자리가 움직일 때마다 열리고 닫히며 전체를 위아래로 밀었습니다. 이제 타일 위에, 포인터가 거기 있는 동안에만 열립니다. [farfromrefug](https://github.com/farfromrefug) 님께 감사드립니다. ([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- ‘고정된 탭을 타일로 표시’가 켜져 있을 때 고정된 행 사이에 놓은 탭, 즐겨찾기, 폴더의 페이지는 타일로 올라가지 않고 선이 보인 자리에서 행으로 남습니다. 행이나 타일 가운데의 왼쪽에 놓아도 그 행 또는 타일 그대로 합쳐집니다. [farfromrefug](https://github.com/farfromrefug) 님께 감사드립니다. ([#670](https://github.com/ZigaoWang/zigzag/issues/670))
- 베타에서 도움말 › Zigzag의 새로운 기능이 이제 업데이트 창처럼 이전 베타 이후 새로워진 내용으로 시작하고, 이어서 버전 전체의 릴리스 노트를 보여 줍니다. 전에는 전체 내용만 있었습니다. 제보해 주신 [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#1000](https://github.com/ZigaoWang/zigzag/issues/1000))
- 아직 로드 중인 페이지가 이제 스페이스 색의 카드로 표시되며, 투명한 유리에서도 뒤가 비치지 않습니다. 조금 걸리면 가운데에 사이트의 아이콘과 이름이 나타나고, 몇 초가 지나면 “평소보다 오래 걸리고 있습니다”라고 표시됩니다. 로드할 수 없는 페이지도 같은 카드 위에 나타납니다. ([#1029](https://github.com/ZigaoWang/zigzag/issues/1029))

## [1.0.1] - 2026-12-20

### 새로운 기능
- ⌘T나 ⌘L 다음에 ↓ 또는 ↑로 검색 제안으로 이동하면 그 단어가 필드에 들어가, Return을 누르기 전에 고칠 수 있습니다. Safari, Chrome, Firefox와 같습니다. 맨 위 행으로 돌아가거나 Esc를 누르면 입력한 내용으로 돌아갑니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#749](https://github.com/ZigaoWang/zigzag/issues/749))

### 수정 사항
- ⌃Tab 탭 전환기에서 ⌃를 누르고 있는 동안 화살표 키로 탭 사이를 이동할 수 있습니다. ⌘Tab의 앱 전환기처럼 ←와 →는 카드 하나, ↑와 ↓는 한 줄씩 이동합니다. 이전에는 macOS가 ⌃←와 ⌃→를 다른 데스크탑으로 이동하는 데 사용했습니다. ([#742](https://github.com/ZigaoWang/zigzag/issues/742))
- Chrome 웹 스토어의 확장 프로그램 페이지 위에 나오는 막대가 확장 프로그램이 더 이상 스토어에 없다는 메시지 등을 끝까지 보여 줍니다. 이전에는 긴 메시지가 잘렸고, 좁은 윈도우나 긴 언어에서는 더 많이 잘렸습니다. ([#774](https://github.com/ZigaoWang/zigzag/issues/774))
- MetaMask 창에 백그라운드 연결이 응답하지 않는다는 메시지가 더 이상 나오지 않습니다. MetaMask는 시작하면 쓰지 않는 전역 객체를 모두 숨기는데, Zigzag가 메시지를 전달하는 데 쓰는 것까지 숨겨서 백그라운드가 창의 요청을 받지 못했습니다. [ethdev279](https://github.com/ethdev279)님께 감사드립니다. ([#741](https://github.com/ZigaoWang/zigzag/issues/741))
- 방문 기록 파일이 잠시 사용 중일 때(다른 Zigzag가 아직 열고 있을 때 등) 방문 기록이 지워지지 않습니다. Zigzag는 파일을 기다리고, 계속 사용 중이면 방문한 페이지는 종료할 때까지 보관하며 저장된 방문 기록은 그대로 둡니다. 이전에는 방문 기록 전체를 손상된 것으로 치우고 빈 상태로 시작했습니다.
- 다운로드 중이거나 일시 정지되었거나 중간에 멈춘 파일은 report.pdf.download처럼 이름 뒤에 .download가 붙어 저장되고, 다운로드가 끝나면 원래 이름이 됩니다. 이전에는 중간에 끊긴 설치 프로그램이나 압축 파일이 다운로드 폴더에서 완료된 파일처럼 보였습니다.
- 한 사이트에서 두 번째로 제안된 강력한 암호는(다른 가입 양식에서, 또는 사이트가 첫 번째 암호를 거절한 뒤) 이제 첫 번째 암호 옆에 저장됩니다. 이전에는 Zigzag가 새 암호를 저장할 수 없다고 했고, 복사해 두지 않았다면 잃어버릴 수 있었습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#750](https://github.com/ZigaoWang/zigzag/pull/750))
- 앞에 둔 채 아무것도 하지 않는 Zigzag가 멈췄는지 확인하려고 1초에 여러 번 깨어나지 않습니다. 이제 할 일이 있을 때만 확인하며, 1초 이상 멈춘 것은 전처럼 기록합니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#751](https://github.com/ZigaoWang/zigzag/pull/751))
- 미니 플레이어에 비디오가 있는 동안, 그 페이지는 비디오가 재생 중이고 페이지가 보일 때만 비디오의 위치를 Zigzag에 알리고, 플레이어가 사이드바에 접혀 있을 때는 전혀 알리지 않습니다. 이전에는 비디오가 일시 정지되었거나 페이지가 보이지 않거나 플레이어가 접혀 있어도 1초에 네 번 알렸습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#752](https://github.com/ZigaoWang/zigzag/pull/752))
- 5분마다 하는 저장에서, 종료하면 끝나는 로그인은 이제 마지막 저장 이후 쿠키가 바뀐 프로필만 저장합니다. 이전에는 아무것도 바뀌지 않았어도 열린 모든 프로필의 쿠키를 매번 읽고 썼습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#753](https://github.com/ZigaoWang/zigzag/pull/753))
- 다크 페이지를 켜면 탭을 많이 열어도 Mac 메모리를 덜 씁니다. 이제 Zigzag는 어두운 화면을 만드는 엔진을 모든 탭에 하나만 둡니다. 이전에는 탭마다 하나씩 두었습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#754](https://github.com/ZigaoWang/zigzag/pull/754))
- 보관함 파일에 같은 즐겨찾기가 두 번 들어 있어도(iCloud에서 합친 사본이나 복원한 백업에서 생길 수 있음) Zigzag가 다시 열리고, 첫 번째 것을 남깁니다. 이전에는 실행할 때마다 종료되었습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#755](https://github.com/ZigaoWang/zigzag/pull/755))
- 저장된 설정에 같은 고정된 확장 프로그램이 두 번 들어 있어도(이전 버전이나 가져오기에서) Zigzag가 종료되지 않습니다. 이제 확장 프로그램은 버튼 하나로 보입니다. 이전에는 다음 탭으로 전환하면 충돌했습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#756](https://github.com/ZigaoWang/zigzag/pull/756))
- 손상된 Firefox 프로필에서 암호를 가져와도 Zigzag가 종료되거나 멈추지 않습니다. 이전에는 깨진 키 파일이나 저장된 암호 파일을 읽다가 충돌할 수 있었습니다. 이제는 손상된 부분에서 멈춥니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#757](https://github.com/ZigaoWang/zigzag/pull/757))
- 책갈피가 많아도 명령 막대에 입력하거나 책갈피 페이지에서 검색할 때 더 빠르게 따라옵니다. 이전에는 처음 몇 개만 보여 주더라도 글자마다 모든 책갈피를 복사했습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#758](https://github.com/ZigaoWang/zigzag/pull/758))
- 주소 막대에 입력할 때 키를 누를 때마다 설정에서 모든 사이트 검색을 다시 읽지 않습니다. 이전에는 키 하나에 여러 번 디코딩했습니다. 이제는 읽어 둔 것을 유지하고, 하나를 바꿀 때만 다시 읽습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#759](https://github.com/ZigaoWang/zigzag/pull/759))
- 긴 페이지에서 찾기 막대에 입력할 때 글자마다 멈칫하지 않습니다. 이전에는 일치하는 부분을 표시하려고 글자마다 페이지 전체를 다시 읽었습니다. 이제는 한 번만 읽고, 페이지가 바뀔 때만 다시 읽습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#760](https://github.com/ZigaoWang/zigzag/pull/760))
- 사이드바에서 탭을 한꺼번에 많이 선택해도(⌘A로 전체 선택 등) 사이드바가 느려지지 않습니다. 이전에는 선택한 행마다 전체 목록에서 자신을 다시 찾았기 때문에, 탭이 많으면 선택할 때마다, 목록이 바뀔 때마다 더 오래 걸렸습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#761](https://github.com/ZigaoWang/zigzag/pull/761))
- 질문에 대한 답을 기다리는 탭이 없을 때 Zigzag가 윈도우를 배치할 때마다 하는 일이 줄어, 탭이 많은 윈도우도 더 부드럽습니다. 이전에는 보여 줄 것이 없어도 배치할 때마다 모든 탭의 패널을 살폈습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#762](https://github.com/ZigaoWang/zigzag/pull/762))
- 큰 PDF 때문에 Zigzag의 PDF 뷰어가 멈추거나 너무 오래 걸려도 Zigzag가 1초 넘게 멈추지 않습니다. 이전에는 윈도우를 기다리게 한 채 파일 전체를 읽어 기억했습니다. 이제는 백그라운드에서 읽습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#763](https://github.com/ZigaoWang/zigzag/pull/763))
- 책갈피 관리자처럼 책갈피를 쓰는 확장 프로그램이 있을 때, 책갈피가 수천 개여도 책갈피를 추가, 이동하거나 이름을 바꿀 때 Zigzag가 멈칫하지 않습니다. 이전에는 무엇이 바뀌었는지 확장 프로그램에 알리려고 책갈피마다 모든 책갈피를 다시 살폈습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#764](https://github.com/ZigaoWang/zigzag/pull/764))
- 방문 기록이 길어도 방문 기록 메뉴를 열 때 Zigzag가 잠깐 멈추지 않습니다. 이전에는 메뉴를 열 때마다 메인 스레드에서 이번 주 방문을 정렬하고 걸렀습니다. 이제는 백그라운드에서 하고, 윈도우는 계속 쓸 수 있습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#765](https://github.com/ZigaoWang/zigzag/pull/765))
- Arc에서 많이 가져온 경우처럼 고정된 페이지와 폴더가 많은 스페이스에서 고정된 페이지를 고정, 이동하거나 제거해도 Zigzag가 잠깐 멈추지 않고, 실행할 때 스페이스도 더 빨리 열립니다. 이전에는 바꿀 때마다 모든 페이지를 모든 폴더와 비교했습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#766](https://github.com/ZigaoWang/zigzag/pull/766))
- 탭을 많이 열어 두어도 명령 막대에 입력할 때 더 빠르게 따라옵니다. 이전에는 입력한 내용을 이미 연 탭을 찾으려고 키를 누를 때마다 열린 모든 탭의 주소를 새로 읽었습니다. 이제는 페이지가 바뀐 탭만 다시 읽습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#767](https://github.com/ZigaoWang/zigzag/pull/767))
- 탭을 수백 개 열어 두어도 사이드바가 멈칫하지 않고 다시 그려집니다. 이전에는 행을 하나 그릴 때마다 모든 탭을 살폈기 때문에, 기다리는 시간이 탭 수의 제곱으로 늘었습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#768](https://github.com/ZigaoWang/zigzag/pull/768))
- 보고 있지 않은 탭의 번역된 페이지가 라이브 피드처럼 새로 추가하거나 바꾸는 텍스트를 계속 번역하지 않습니다. 그동안 들어온 내용은 탭으로 돌아갈 때 번역됩니다. 이전에는 내용이 자주 바뀌는 페이지 때문에 백그라운드에서 번역이 계속 돌아갔습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#769](https://github.com/ZigaoWang/zigzag/pull/769))
- Zigzag 설정이나 Mac 설정에서 페이지 간 쓸어넘기기를 끄면, 스크롤, 클릭, 페이지 로드 후에 뒤로 또는 앞으로 쓸어넘기기용 페이지 이미지를 찍지 않습니다. 이전에는 쓸어넘기기로 보일 일이 없는데도 계속 찍었습니다. 쓸어넘기기를 다시 켜면 바로 다시 찍습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#770](https://github.com/ZigaoWang/zigzag/pull/770))
- 탭을 많이 열어 두어도 Zigzag가 탭이 열려 있는 동안 모든 탭 페이지의 원본 크기 그림을 메모리에 들고 있지 않습니다. 마지막으로 떠난 탭들은 화면 약 12개 분량까지 그림을 바로 쓸 수 있게 두고, 더 오래된 탭은 압축한 사본을 둡니다. 그런 탭으로 돌아가면 페이지가 나오기 전에 잠깐 페이지의 색이 보입니다. 이전에는 Retina 디스플레이에서 본 탭마다 약 16MB를 써서 탭 100개면 그림에만 1.5GB 넘게 썼습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#772](https://github.com/ZigaoWang/zigzag/issues/772))
- 주소 필드, 명령 막대, 찾기 막대나 이름 바꾸기에서 입력한 뒤 페이지에서 ⌘Z를 눌러도 더 이상 Zigzag가 종료되지 않습니다. 필드를 벗어나면 그 입력이 창의 실행 취소에서 빠지므로, ⌘Z는 이전처럼 사이드바에서 마지막으로 바꾼 것을 취소합니다. 이전에는 그사이 바뀐 텍스트에 예전 입력을 다시 적용하려다 충돌할 수 있었습니다. ([#786](https://github.com/ZigaoWang/zigzag/issues/786))
- ZeroOmega(Proxy SwitchyOmega 3)가 Zigzag를 다시 시작해도 프록시 프로필을 유지합니다. ZeroOmega가 추가하는 메뉴 항목에 WebKit이 받지 않는 ftp:// 페이지가 들어 있었고, 그 오류 때문에 ZeroOmega가 설정을 초기화했습니다. 이제 Zigzag는 WebKit이 받지 않는 패턴을 빼고 항목을 만들며, 모든 확장 프로그램에 적용됩니다. 이전에는 Firefox 부가 기능에만 적용되었습니다. [chiimagnus](https://github.com/chiimagnus)님께 감사드립니다. ([#788](https://github.com/ZigaoWang/zigzag/issues/788))
- 첫 iCloud 동기화에서 iCloud에 이미 있는 폴더와 이 Mac의 같은 위치에 있는 같은 이름의 다른 폴더가 더 이상 뒤섞이지 않습니다. 두 폴더 모두 남고, iCloud에 있는 폴더는 iCloud에 있는 그대로이며, 매번 같은 결과가 나옵니다. ([#962](https://github.com/ZigaoWang/zigzag/issues/962))
- 메뉴를 잠시 열어 둔 뒤에도 새로운 탭에서 이미지 열기와 새로운 탭에서 비디오 열기가 다시 탭을 엽니다. Outlook 연락처 사진 같은 경우입니다. 팝업 차단이 이를 막고 있었습니다. ([#968](https://github.com/ZigaoWang/zigzag/issues/968))
- Arc에서 가져올 때 Arc에서 이름이 비어 있던 고정된 탭은 이제 페이지 제목을 씁니다. 전에는 이름 없이 들어왔습니다.
- Arc에서 다시 가져올 때 이름이 같은 Arc 스페이스 두 개가 이제 각자 자기 스페이스로 합쳐집니다. 전에는 둘 다 첫 번째로 합쳐져서 두 번째의 고정된 탭도 그곳에 추가되었습니다.
- 큰 Arc 라이브러리를 가져올 때 Arc의 사이드바를 읽는 동안 Zigzag가 더 이상 멈추지 않습니다. 이제 파일을 먼저 백그라운드에서 읽습니다.
- 설치했지만 한 번도 로그인하지 않은 Arc에서 가져오면 이제 Arc가 이 Mac에 아직 스페이스를 저장하지 않았으니 먼저 Arc를 열고 로그인하라고 알려 줍니다. 전에는 스페이스를 읽을 수 없었다고만 했습니다.

## [1.0.0] - 2026-12-12

Markdown과 코드부터 Word와 Pages 문서까지 파일이 탭에서 열리고, 패스키가 로그인 필드 아래에 표시됩니다. 책갈피는 선택 사항인 책갈피 막대와 함께 별도의 보관함이 되었고, 사이트 검색은 검색한 사이트를 기억합니다. 이제 iCloud와 동기화에 열린 탭과 확장 프로그램도 포함할 수 있으며, AI 앱에는 사용자가 건넨 탭만 허용할 수 있습니다. 미니 플레이어를 사이드바에 고정할 수 있고, 탭을 전환할 때 더 이상 페이지가 그려질 때까지 기다리지 않으며, 쓸어넘기기, 사이트 제어, 설정과 Zigzag의 패널이 더 차분해지고 어디서나 가지런히 정렬됩니다.

### 새로운 기능
- '열기' 파일 유형은 파일을 임시 파일에 보관할 수 있습니다. macOS가 비우는 시스템 임시 폴더 안의 Zigzag 전용 폴더입니다. 다운로드 폴더는 '다운로드 저장 위치'에 따라 파일을 보관하고, '다른 폴더'는 규칙의 폴더에 저장합니다. 아직 다운로드 중인 파일은 다운로드 패널에서 클릭하면 완료 후 열립니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#612](https://github.com/ZigaoWang/zigzag/issues/612))
- 사이트 제어에서 권한을 차단하면 이제 새로 고침 없이 열려 있는 해당 사이트의 페이지에 바로 적용됩니다. 카메라와 마이크가 종료되고, 위치가 중단되며, WebRTC 통화가 닫히고, 알림이 사라집니다. 위치를 다시 허용하면 열려 있는 페이지에서도 작동하며, 방금 허용한 권한은 어디서 변경할 수 있는지 한 줄로 알려 줍니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#545](https://github.com/ZigaoWang/zigzag/issues/545))
- WebRTC도 다른 권한처럼 허용 안 함, 허용, 기억하기로 묻고, 사이트 제어의 해당 행에는 묻기, 허용, 차단이 있습니다. 기억하기 없이 허용하면 그 탭에서만 유지됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#545](https://github.com/ZigaoWang/zigzag/issues/545))
- 주소 막대에 페이지가 사용하는 기기마다, 즉 카메라와 마이크마다 버튼이 표시됩니다. 클릭하면 통화를 끝내지 않고 해당 기기를 끄거나 다시 켜고, 오른쪽 클릭하면 중지하거나 사이트에 대한 답을 기억합니다. 둘 중 하나를 사용하는 페이지의 탭에는 제목 뒤에 주황색 점이 표시됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#557](https://github.com/ZigaoWang/zigzag/issues/557))
- 사이트가 이전 및 다음을 제공하면 YouTube의 재생목록처럼 미니 플레이어에 ‘이전 비디오’와 ‘다음 비디오’가 표시되므로, 페이지로 돌아가지 않고도 넘어갈 수 있습니다. ([#565](https://github.com/ZigaoWang/zigzag/issues/565))
- Markdown 파일이 페이지처럼 탭에서 서식이 적용된 채로 열립니다. Mac에 있는 .md 파일이나, 사이트가 Markdown 또는 .md 주소의 일반 텍스트로 보내는 파일이 해당됩니다. 표, 작업 목록, 코드는 GitHub에서처럼 보이고, 파일 옆의 링크와 사진도 작동하며, 상단의 ‘소스’를 누르면 일반 텍스트가 표시됩니다. Split View, 찾기, 확대/축소, 프린트, 읽기 도우미에서도 작동하며, 파일 안의 어떤 것도 실행될 수 없습니다. ([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- Word, Excel, PowerPoint, Pages, Numbers, Keynote, RTF 문서가 macOS의 훑어보기로 탭에서 읽기 전용으로 열리며, 상단에 이름, 앱에서 열기, Finder에서 보기 또는 다운로드가 표시됩니다. 사이트의 문서는 로그인된 상태로 가져와 다운로드 폴더를 거치지 않고 표시되며, 첨부 파일로 보내진 문서는 이전처럼 다운로드됩니다. Mac의 폴더는 파일을 깔끔하게 보여 주는 목록으로 표시되고, 열을 클릭하면 이름, 종류, 크기, 날짜순으로 정렬되며, 숨겨진 파일은 ‘숨겨진 파일 보기’로 볼 수 있습니다. 파일을 클릭하면 탭에서 열립니다. ([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 텍스트, 코드, JSON, CSV 파일도 페이지처럼 탭에서 열립니다. 코드와 일반 텍스트는 줄 번호와 함께, 자주 쓰는 언어에는 은은한 색으로 표시되고 줄 바꿈 스위치도 있습니다. JSON은 접을 수 있는 트리로, CSV와 TSV는 스크롤해도 머리글 행이 위에 남는 표로 표시됩니다. 위쪽의 원본을 누르면 파일을 그대로 보여줍니다. 웹 사이트가 보내는 텍스트, JSON, CSV도 같은 방식으로 열리며, 다운로드로 보낸 파일은 그대로 다운로드됩니다. ([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- Safari에서처럼 패스키를 지원하는 사이트에서 Mac에 저장된 패스키가 로그인 필드 아래에 나타납니다. 하나를 선택하고 Touch ID로 로그인하세요. Zigzag는 그곳에서 ‘저장된 패스키 사용’을 선택하거나 ‘설정 › 암호’에서 ‘허용’을 선택할 때만 macOS에 접근을 요청하며, 그 후에는 ‘시스템 설정 › 개인정보 보호 및 보안’에 표시되어 그곳에서 변경할 수 있습니다. ([#559](https://github.com/ZigaoWang/zigzag/issues/559))
- ‘설정 › 검색’의 ‘사이트 검색’에 주소 막대에서 키워드를 입력하고 Tab 키를 눌러 검색할 수 있는 사이트가 표시됩니다. 예를 들어 yt는 YouTube입니다. 사이트 검색은 검색한 사이트를 기억하므로, 사이트의 검색창에서 한 번 검색하면 이후에는 주소 막대에 사이트 이름을 입력하고 Tab 키를 눌러 그 사이트를 검색할 수 있습니다. Zigzag 사이트를 포함해 아무 사이트나 클릭해 편집하거나 끌 수 있으며, 모든 사이트의 편집 시트와 오른쪽 클릭 메뉴에 삭제가 있습니다. 삭제한 기본 제공 사이트는 기본 제공 아래의 Zigzag 사이트 복원으로 되돌아옵니다. 사이트를 추가하려면 그 사이트에서 아무거나 검색하고 결과 페이지 주소를 붙여 넣으세요. 개인 정보 보호 윈도우에서는 아무것도 기억하지 않으며, 사이트는 다른 설정과 함께 동기화되고 백업됩니다. ([#583](https://github.com/ZigaoWang/zigzag/issues/583), [#710](https://github.com/ZigaoWang/zigzag/issues/710))
- ‘설정 › 일반 › iCloud와 동기화’에 ‘동기화 세부사항’이 생겼습니다. iCloud에 있는 항목을 종류별로, 마지막 동기화 시각, 보내기 대기 중인 변경 사항 수, iCloud가 거부한 변경 사항, 그리고 ‘지금 동기화’를 보여 줍니다. ‘도움말 › 문제 보고’ 끝에는 최근 동기화 단계 200개가 시각과 레코드 종류와 함께 들어가며, 주소나 제목은 들어가지 않습니다.
- '설정 › 일반'의 'iCloud와 동기화'에서 항목마다 스위치로 동기화할 항목을 선택할 수 있습니다. 이전처럼 스페이스 및 고정된 탭, 즐겨찾기, 설정을 동기화하고, 이제 열린 탭과 확장 프로그램도 동기화할 수 있습니다. 열린 탭을 켜면 모든 Mac에서 각 스페이스의 탭이 같아지고, 닫은 탭은 모든 곳에서 닫힙니다. 확장 프로그램을 켜면 추가한 확장 프로그램이 다른 Mac에서 제안되며, 사용자 없이 추가되지는 않습니다. 두 항목 모두 처음에는 꺼져 있습니다. ([#595](https://github.com/ZigaoWang/zigzag/issues/595))
- 확장 프로그램을 특정 사이트에서만 끄고 나머지 사이트에서는 켜 둘 수 있습니다. '모든 사이트에서' 또는 '클릭할 때'를 선택하면 설정 › 확장 프로그램에 '제외된 사이트'가 표시되고, 주소 옆의 '사이트 접근' 메뉴에서 지금 있는 사이트에서 끌 수 있습니다. 사이트는 하위 도메인도 포함하므로 youtube.com은 music.youtube.com도 포함하며, 높은 에너지 사용 알림에서 끈 사이트도 여기에 표시됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#603](https://github.com/ZigaoWang/zigzag/issues/603), [#610](https://github.com/ZigaoWang/zigzag/pull/610))
- 설정 › 확장 프로그램의 '이 Mac의 앱에서'에 StopTheMadness Pro처럼 앱 안에 들어 있는 Safari 웹 확장 프로그램도 Chrome용 확장 프로그램과 함께 표시되며, 각 항목에 어떤 브라우저용인지와 어떤 앱에 포함되어 있는지가 나옵니다. Safari용은 앱 안에 있는 그대로 읽고 복사하지 않으므로 앱을 업데이트하면 함께 업데이트됩니다. Safari 자체가 필요한 기능은 작동하지 않을 수 있습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#604](https://github.com/ZigaoWang/zigzag/issues/604), [#605](https://github.com/ZigaoWang/zigzag/pull/605))
- AI 앱이 백그라운드에서 작업하는 동안, 사이드바 아래쪽 스페이스 전환기 끝에 포인터 키가 생깁니다. 이를 클릭하거나 마지막 스페이스 너머로 쓸어 넘기면 AI 앱 윈도우가 내 윈도우 자리에 나타납니다. AI 앱 윈도우를 닫으면 가려지기만 하며, 이제 그렇게 표시됩니다: 닫기 버튼과 파일 › 윈도우 닫기가 가리기로 표시되고 탭은 그대로 남습니다. ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- AI 앱이 내가 넘겨준 탭만 사용하게 할 수 있습니다. 설정 › 자동화의 AI 앱 사용 범위에서 내가 넘겨준 탭만을 선택한 다음, 사이드바의 탭 메뉴나 명령 막대에서 탭을 넘겨주세요. 앱에는 넘겨준 탭과 백그라운드에서 연 탭만 보이며, 넘겨준 탭은 제목 뒤에 작은 포인터 표시가 붙습니다. 그 표시를 클릭하거나 페이지 위 막대의 되찾기를 누르면 다시 나만의 탭이 됩니다. ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- AI 앱이 전용 윈도우에서 작업할 때, 앱이 한 사이트의 로그인 상태를 요청할 수 있습니다. Zigzag가 앱과 사이트를 알려 주는 카드를 보여 주고, 허용할 때만 선택한 프로필에서 그 사이트의 쿠키를 AI Apps 프로필로 복사합니다. 암호, 패스키, 다른 사이트는 절대 포함되지 않으며 앱은 쿠키를 볼 수 없습니다. 설정 › 자동화에 넘겨준 항목이 표시되고, 각각 되찾기로 되돌릴 수 있습니다. ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- 파일 전달 규칙은 시트의 ‘전달 파일 저장 위치’에서 macOS가 비우는 임시 폴더인 ‘임시 파일’에 파일을 둘 수 있습니다. 모든 규칙은 다운로드 폴더로 시작하며 이전처럼 저장합니다. 전달된 행은 다운로드 패널에서 파일이 어디로 갔는지 알려 주고, 전달되지 않은 파일은 다운로드 폴더로 옮겨집니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#589](https://github.com/ZigaoWang/zigzag/issues/589))
- ‘확장 프로그램 받기’에서 Apple이 직접 고른 Safari 확장 프로그램 목록도 열 수 있습니다. 메뉴에서 Firefox 부가 기능 다음, 세 번째입니다. 사용자 지역의 App Store가 탭에서 열리며, 그곳에서 설치한 Safari 확장 프로그램은 설정 › 확장 프로그램의 ‘이 Mac의 앱에서’에 표시됩니다. ([#634](https://github.com/ZigaoWang/zigzag/issues/634))
- 설정 › 확장 프로그램의 파일에서 설치…로 직접 만든 확장 프로그램이나 이전 버전 같은 Chrome 확장 프로그램의 .crx 파일도 추가할 수 있으며, 이렇게 추가한 것은 Chrome 웹 스토어에서 업데이트되지 않습니다. ([#665](https://github.com/ZigaoWang/zigzag/issues/665))
- 고정된 탭과 별개인 책갈피: 책갈피 메뉴, 탭의 컨텍스트 메뉴 또는 명령 막대의 페이지를 책갈피에 추가…로 페이지를 보관하고, 책갈피 › 책갈피 보기(⌥⌘B)로 폴더에 정리하며, 선택 사항인 책갈피 막대가 페이지 위에 표시되고(⇧⌘B), 이제 파일 › 다른 브라우저에서 가져오기…는 다른 브라우저의 책갈피를 고정된 탭의 스페이스 대신 책갈피로 가져오며, Arc의 스페이스와 고정된 탭은 전과 같이 들어옵니다. 확장 프로그램의 책갈피 API도 책갈피를 사용합니다. ([#630](https://github.com/ZigaoWang/zigzag/issues/630))
- AI 앱은 Zigzag가 탭에서 앱, 사이트, 각 파일을 밝히며 묻는 질문에 허용하면 Mac의 파일을 페이지에 업로드할 수 있습니다. ([#666](https://github.com/ZigaoWang/zigzag/issues/666))
- 링크나 파일을 전달하는 규칙은 이제 다운로드 패널에 규칙의 말로 어디로 갔는지 알려 주는 행을 남기며, 이 행은 다시 실행한 뒤에도 남아 있습니다. 링크의 행에는 열 것이 없습니다. 전달이 끝나면 다운로드 버튼의 링이 한 번 깜박이고, Zigzag가 다른 앱 뒤에 있으면 Dock 아이콘이 한 번 튑니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#677](https://github.com/ZigaoWang/zigzag/issues/677))
- 도움말 › 문제 보고에 GitHub에서 보고하기가 추가되어, 버전과 Mac 모델만 채운 새 이슈를 탭에서 엽니다. 메일 링크가 다른 브라우저의 웹메일로 열릴 때를 위해 지원 주소를 복사 버튼과 함께 보여 줍니다. 스크린샷이나 비디오는 이메일이나 이슈로 끌어다 놓을 수 있으며, 보고서도 마찬가지입니다. 도움말 › GitHub의 Zigzag는 Zigzag 탭에서 열리고, Zigzag에 관하여의 소스 코드 행에는 GitHub에서 별표 주기가 표시됩니다. ([#684](https://github.com/ZigaoWang/zigzag/issues/684))
- 실행 후 첫 탭을 열 때 Zigzag가 잠깐 멈추지 않습니다. 어두운 페이지에 쓰는 사이트별 수정 사항은 실행하는 동안 백그라운드에서 읽습니다. ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 설정 › 탭에 마우스 휠로 부드럽게 스크롤이 추가되었습니다. 휠을 한 칸 돌릴 때마다 Firefox처럼 절반 거리를 부드럽게 스크롤하며, 포인터 아래의 영역과 휠을 직접 처리하는 웹 사이트는 이전처럼 작동합니다. 트랙패드와 Magic Mouse에는 영향을 주지 않으며 처음에는 꺼져 있습니다. [farfromrefug](https://github.com/farfromrefug) 님께 감사드립니다. ([#618](https://github.com/ZigaoWang/zigzag/issues/618))
- 이제 주소 막대에서 Google Drive와 Gmail을 검색할 수 있습니다. drive 또는 gmail을 입력하고 Tab 키를 누르면 파일이나 메일을 검색합니다. [marjorie-lixo](https://github.com/marjorie-lixo) 님께 감사드립니다. ([#710](https://github.com/ZigaoWang/zigzag/issues/710))
- 설정 › 모양에 다크 PDF의 이미지가 추가되었습니다. PDF의 다크 페이지에서 이미지를 어둡게 또는 그레이스케일로 표시할 수 있어, 밤에 밝은 이미지가 눈에 띄지 않습니다. 선택하기 전에는 이미지가 그대로 표시됩니다. ([#673](https://github.com/ZigaoWang/zigzag/issues/673))
- 사이드바에서 접힌 폴더 위에 포인터를 잠시 두면 옆의 패널에 폴더의 탭이 나열됩니다. 탭을 클릭하면 열리고 폴더는 접힌 상태로 유지됩니다. 탭이 8개를 넘는 폴더는 상단에 필터가 있습니다. 필터를 클릭하고 입력하면 이름이나 주소로 목록을 좁힐 수 있고, 화살표 키와 Return으로 고를 수 있습니다. ([#671](https://github.com/ZigaoWang/zigzag/issues/671))
- 미니 플레이어를 사이드바에 고정할 수 있습니다. 플레이어나 지금 재생 중 행에서 사이드바에 고정을 클릭하거나 설정 › 탭 › 미니 플레이어에서 사이드바에를 선택하면 비디오가 그 행 바로 위에 놓여 페이지를 가리지 않습니다. 버튼을 다시 클릭하면 다시 떠 있고, 최소화 버튼을 누르면 행 안으로 접힙니다. 사이드바를 가리면 떠 있다가, 사이드바가 다시 보이면 제자리로 돌아갑니다. ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 설정 › 탭 › Vim 키를 켜면 Zigzag Mini의 명령 막대, ⌃⌘N으로 여는 명령 막대, 화면 가장자리에서 꺼내는 사이드바의 새 탭 명령 막대에서도 ⌃J와 ⌃K로 목록을 이동합니다. 이전에는 브라우저 윈도우의 명령 막대에서만 됐습니다. [Laughing0900](https://github.com/Laughing0900) 님께 감사드립니다. ([#717](https://github.com/ZigaoWang/zigzag/issues/717))
- 사이트 제어와 설정 › 개인정보 보호 › 사이트의 사용자 에이전트 메뉴에 있는 Safari (최신)은 이전 버전을 거부하는 사이트에 최신 Safari로, Mac의 Safari가 더 새로우면 그 버전으로 알립니다. Zigzag가 Slack에 다른 Safari로 알릴 때도 이제 고정된 Safari 26 대신 최신 Safari로 알립니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#719](https://github.com/ZigaoWang/zigzag/issues/719))
- 사이트가 브라우저가 너무 오래되었거나 지원되지 않는다는 페이지로 Zigzag를 거부하면, 알림이 이를 알리고 사용자 에이전트를 바꿀 수 있는 사이트 제어를 열어 줍니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#721](https://github.com/ZigaoWang/zigzag/issues/721))
- 설정 › 탭에 탭 잠재우기 시간이 생겼습니다. 보지 않은 탭이 깨어 있는 시간을 15분부터 4시간까지, 또는 안 함으로 고를 수 있습니다. 기본값은 여전히 1시간이며, Mac의 메모리가 부족하면 탭을 계속 더 일찍 잠재웁니다. [xtyrrell](https://github.com/xtyrrell) 님께 감사드립니다. ([#725](https://github.com/ZigaoWang/zigzag/issues/725))

### 변경 사항
- 이제 확장 프로그램을 개수 제한 없이 고정할 수 있습니다. 주소 막대에는 세 개가 보이고, 나머지는 고정된 버튼 끝의 » 버튼 안에 들어가서 고정한 확장 프로그램 모두 한 번의 클릭으로 열 수 있습니다. 아이콘과 배지와 함께 목록으로 보여 주고, 고정 버튼처럼 열며, 그중 하나가 조치를 기다리면 알림 점이 표시됩니다. 고정하지 않은 확장 프로그램은 사이트 제어에 그대로 있습니다. 고정은 모든 사이트에 적용되므로 확장 프로그램 메뉴의 항목이 주소 막대에 고정과 주소 막대에서 고정 해제로 바뀌었습니다. ([#596](https://github.com/ZigaoWang/zigzag/issues/596))
- 번역 제안이 페이지의 언어를 알려 주는 대신 “이 페이지를 프랑스어에서 번역할까요?”라고 묻습니다.
- 백그라운드에서 AI 앱 실행이 이제 설정 › 자동화의 AI 앱 사용 범위에 있는 세 가지 선택 중 하나가 되었습니다: 모든 탭, 내가 넘겨준 탭만, 전용 윈도우(백그라운드). 기존 설정은 그대로 유지되며, AI 앱을 처음 켜면 내가 넘겨준 탭만으로 시작합니다. ([#607](https://github.com/ZigaoWang/zigzag/issues/607))
- 스페이스 편집기가 이제 흔들리지 않습니다. 색상환과 음영은 항상 보이고, 효과 아래로 접히는 항목이 없으며, 아직 쓸 수 없는 항목은 숨기지 않고 흐리게 표시합니다. 슬라이더는 음영, 투명도, 텍스처이고, 빈 페이지의 사진은 별도의 배경 행에 있으며, 기본 색상 사용은 맨 아래의 버튼입니다.
- 시작하기가 Zigzag의 다른 부분과 같은 모습이 되었습니다. 카드는 평소의 글자 크기와 키캡을 쓰고 화면 밖으로 잘리지 않으며, 페이지 가운데에 놓이고 단계가 바뀌어도 너비가 그대로입니다. 사방 여백이 고르고, 모서리가 안쪽 키와 버튼에 맞춰 둥급니다. 모든 단계에 단계 번호와 건너뛰기 버튼이 표시되고, 그 옆의 ×는 가이드를 끝내기 전에 한 번 더 물어보므로 잘못 클릭해도 가이드가 끝나지 않습니다. 계속하기를 누르면 단계로 돌아가고, 투어 끝내기를 누르면 끝납니다. 클릭할 곳을 두르는 링은 모든 면에서 같은 간격과 같은 모서리를 유지하며, 더 이상 빛나거나 깜빡이지 않습니다.
- 사이트 제어가 짧아지고 자주 바꾸는 항목을 보여 줍니다. 페이지 동작이 한 줄에 놓이고, 그 아래에 확대/축소, 광고 차단, 다크 페이지, 권한이 이어지며, 스위치는 각각 한 줄을 차지합니다. 알림이나 카메라처럼 사이트가 요청한 것은 권한 페이지에 있고, 그 줄에서 개수를 알려 줍니다. 탭 깨어 있게 유지, 사용자 에이전트, 윈도우 안에서 전체 화면 유지, 이 Mac의 앱, 열기 위치, 호환성 모드는 패널의 한 페이지인 '이 사이트에 대한 추가 설정'에 있으며, 호환성 모드는 사이트에서 켜져 있는 동안 첫 페이지에도 표시됩니다. 연결 표시는 사이트 이름 아래의 작은 한 줄로, 포인터를 올리면 밝아지고 화살표가 나타납니다. 다크 페이지의 선택 항목은 '설정 따르기' 대신 '자동'이라고 표시되는 작은 메뉴입니다. 확장 프로그램은 마지막에, 고정한 것부터 '확장 프로그램' 머리말 아래에 나오고, '관리'는 그 끝에 있습니다. 라이트 모드에서 꺼진 스위치가 더 잘 보이고, 손가락으로 패널을 열면 행이 더 높아지며, 캡처 카드의 ×는 둥글고 전체 페이지 이미지는 카드 속으로 완전히 사라지듯 흐려집니다. ([#384](https://github.com/ZigaoWang/zigzag/issues/384), [#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 탭에서 연 파일이 하나의 Mac 앱처럼 보입니다. 모든 형식에 같은 막대가 위에 있으며, 파일의 아이콘과 이름, 앱 아이콘이 있는 해당 앱에서 열기, Finder에서 보기, 그리고 필요한 곳에 줄 바꿈과 미리보기 또는 원본이 있습니다. Word 등의 문서는 미리보기의 회색 바탕 위에 탭을 가득 채우고, 코드는 SF Mono와 Xcode의 색상으로 표시되며 줄 바꿈된 줄은 들여쓰기 아래에서 시작합니다. CSV는 간결한 Numbers 표처럼 보이고, 사이드바의 파일 탭에는 Finder의 아이콘이 표시되며 PDF도 마찬가지입니다. ([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 메뉴 막대가 간결해졌습니다. ‘파일’과 ‘보기’에는 매일 쓰는 항목만 남기고, 탭, 스페이스, Split View를 오가고 정리하는 항목은 각각 ‘보기’의 하위 메뉴로 모아 ‘개발자’ 옆에 두었습니다. ‘탭 복제’, ‘탭을 새로운 윈도우로 이동’, ‘페이지 잠재우기’는 이제 ‘보기 › 탭’에 있습니다. 모든 단축키는 전처럼 작동하며, ‘설정 › 단축키’는 ‘탭 › 탭 중첩’처럼 하위 메뉴와 함께 각 단축키를 보여 줍니다. ([#585](https://github.com/ZigaoWang/zigzag/issues/585))
- 다운로드가 끝나면 다운로드 패널이 ‘다운로드’ 버튼에서 열려 그 파일만 보여 주고, 나머지는 ‘모든 다운로드 보기’에 있으며, 몇 초 뒤에 닫힙니다. 직접 열면 가장 최근 항목이 맨 위에 오며, 지난 한 시간의 다운로드와 아직 받는 중인 다운로드를 보여 주고, 그보다 이전 항목은 ‘모든 다운로드 보기’에 있습니다. ([#586](https://github.com/ZigaoWang/zigzag/issues/586))
- 탭이 열려 있지 않은 윈도우에 방문 기록이나 설정처럼 Zigzag 자체 페이지가 표시됩니다. 스페이스의 색상 또는 사진 위에 ZIGZAG 워드마크가 있으며, 라이트와 다크 모두에서 처음부터 보입니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#555](https://github.com/ZigaoWang/zigzag/issues/555), [#562](https://github.com/ZigaoWang/zigzag/pull/562))
- 화면 가장자리에서 꺼내는 사이드바에서 새 탭과 ⌘T가 브라우저 윈도우를 앞으로 가져오지 않고, 지금 쓰는 화면의 사이드바 옆에 명령 막대를 엽니다. 고른 결과는 평소처럼 윈도우에서 열리고, Esc를 누르면 사이드바는 그대로 둔 채 막대가 닫힙니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#560](https://github.com/ZigaoWang/zigzag/issues/560), [#598](https://github.com/ZigaoWang/zigzag/pull/598))
- 방문 기록, 보관함, 설정이 하나의 앱처럼 보입니다. 방문 기록과 보관함은 설정처럼 Mac만이 아니라 윈도우에 맞춰 밝거나 어두워지고, 머리글도 설정과 맞춰 정렬됩니다. 설정에서 접을 수 있는 상자(단축키의 각 메뉴, 사이트의 권한)의 마우스를 올렸을 때의 표시가 둥근 모서리 안에 머물고, 메뉴의 단축키는 이름이 시작하는 만큼 상자 가장자리에서 떨어져 끝납니다. ([#584](https://github.com/ZigaoWang/zigzag/issues/584))
- 열려 있는 고정된 탭과 즐겨찾기에는 테두리나 링 없이 은은한 배경이 깔립니다. 열려 있지 않은 페이지는 Safari와 Chrome처럼 평평하게 표시됩니다. ([#577](https://github.com/ZigaoWang/zigzag/issues/577))
- ‘도움말 › 문제 보고’에 페이지 스크롤에 영향을 주는 설정도 들어갑니다. 다크 페이지, 주소 막대 위치, 페이지 간 쓸어넘기기, 그리고 Zigzag가 초당 60프레임 가까이로 맞춰 둔 사이트 수와, 마지막으로 연 뒤 맞춘 사이트입니다.
- 뒤로 및 앞으로 스와이프가 매번 같은 모습으로 보입니다. 페이지 이름 패널은 스와이프를 시작한 가장자리, 페이지 세로 가운데에 항상 같은 크기로 나타나고, 긴 이름은 “…”로 줄여 표시합니다. 패널이 나타나고 이전 페이지가 밝아지는 곳은 손을 떼면 돌아가는 바로 그 지점이며, 스와이프 속도와는 상관없고 페이지는 손가락 아래에 그대로 붙어 있습니다. 빠른 플릭은 그대로 작동합니다. 사진이 없는 페이지는 패널에 이름이 표시되는 동안 색만 보여 줍니다.
- AI 앱이 탭을 사용하는 동안 페이지 맨 위의 띠에 앱이 하고 있는 일(페이지 읽기, ‘검색’에 입력하기 등)이 한 문장으로 표시되며, 중지 버튼과 넘겨준 탭에서는 되찾기 버튼도 있습니다. 페이지 위에 떠 있던 막대를 대신하며, 페이지는 띠 아래로 내려가고 페이지 테두리는 스페이스의 색이 되고, 사이드바의 탭 행에는 제목 뒤에 움직이는 작은 포인터가 표시됩니다. 앱이 끝나거나 세션이 끝나거나 중지를 누르면 띠에 그렇게 표시된 뒤 사라집니다. AI 앱에 넘겨준 탭과 AI 앱 스페이스의 키에는 이제 반짝임 대신 포인터가 표시됩니다. ([#631](https://github.com/ZigaoWang/zigzag/issues/631))
- 탭에서 연 Word, Excel, PowerPoint, RTF 문서를 페이지처럼 확대할 수 있습니다. 핀치하거나 ⌘+, ⌘−로 페이지와 같은 단계로 확대·축소되고, 어떤 크기에서도 선명하며, 탭이 문서마다 확대 비율을 기억합니다. 윈도우 너비에 맞춰 열리고 ⌘0을 누르면 다시 너비에 맞춰지며, 이제 PDF에서도 그렇습니다. PDF의 오른쪽 클릭 메뉴에는 실제 크기가 있습니다. 스크롤 막대는 얇고 스크롤할 때만 보입니다(시스템 설정에서 항상 보기로 한 경우 제외). ([#566](https://github.com/ZigaoWang/zigzag/issues/566))
- 탭 개요에서 보고 있던 탭은 카드로만 표시되고 링이 겹치지 않습니다. 빈 페이지의 카드는 제목을 두 번 보여 주지 않고 아이콘을 표시하며, ‘중복 탭 닫기’는 버튼처럼 보입니다. 둥근 버튼의 끝이 매끄러워져 알림의 ‘실행 취소’ 옆에 회색 선이 생기지 않습니다.
- 파일에서 코드 위의 ‘줄 바꿈’은 체크상자가 되었고, Markdown 표는 CSV 표처럼 보이며, 작업 목록의 상자는 Zigzag의 체크상자로 다른 항목과 줄이 맞습니다. 보관함은 보관을 켜는 방법을 분명히 알려 주고, 다운로드 패널의 ‘완료되면 열기’ 표시는 더 이상 버튼처럼 보이지 않으며, 빈 다운로드는 0바이트로 표시됩니다.
- 다운로드 규칙 및 파일 유형 시트에서 모든 컨트롤이 같은 가장자리에서 시작하고, 스위치가 평소 크기로 표시되며, 스크롤할 때도 필드와 안내 문구가 스크롤 막대에 가리지 않습니다. 저장으로 설정한 파일 유형에는 해당되지 않는 개인 정보 보호 윈도우 스위치와 토큰 목록이 더 이상 표시되지 않으며, 시트 이름은 파일 유형 추가와 파일 유형 편집입니다.
- 설정 › 다운로드에서 빈 목록을 차분한 한 줄로 알려 주고, 주소 테스트는 테스트할 파일 유형이나 규칙이 있을 때 표시됩니다. 스페이스 편집기에서는 레이블이 Zigzag의 다른 양식과 같은 모습이 되고, 배경 원은 색상 원과 같은 크기가 되며, 기본 색상 사용은 되돌릴 것이 없는 동안 흐려진 버튼 대신 차분한 글자로 표시됩니다.
- 브라우징 시작 등 스페이스 색상의 버튼은 포인터를 올리면 눈에 띄게 밝아집니다.
- 다운로드 패널은 다운로드가 생기고 사라질 때 버튼 위에서 늘어나고 줄어들며, 다른 알림으로 바뀌는 알림은 새 메시지로 서서히 바뀌고, Zigzag Mini의 막대는 위쪽 가장자리에서 내려옵니다. 설정 › 모양의 '동작 줄이기'가 이제 방문 기록과 Zigzag의 다른 페이지에도 적용됩니다.
- 스페이스 사이를 쓸어 넘기면 두 스페이스의 색상이 띠 모양 대신 사이드바 전체에 나란히 표시되고, 다운로드 버튼의 원도 그대로 유지됩니다. 뒤로 또는 앞으로 쓸어 넘길 때 움직이는 페이지에 가는 테두리가 생겨 흰 페이지 위에서도 흰 페이지가 구분됩니다.
- PDF 뷰어에서 더 이상 하이라이트나 메모를 만들지 않습니다. 미리보기나 다른 앱에서 만든 하이라이트와 메모를 포함해 PDF를 보여 주며, 표시하려면 다운로드로 파일을 저장해 그 앱에서 하면 됩니다. ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- Mac에 있는 PDF에는 더 이상 다운로드 버튼이 없습니다. 다른 파일처럼 위쪽 막대에 미리보기에서 열기와 Finder에서 보기가 있습니다. 웹에서 연 PDF는 다운로드가 그대로 있습니다. ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- 탭이 열려 있지 않은 스페이스의 빈 페이지가 이제 사이드바와 같은 면으로 표시됩니다. 투명 유리에서는 같은 비치는 유리와 색상, 반투명 유리나 불투명 스페이스에서는 같은 색상이라 창 전체가 한 덩어리로 보이고, 그 위에 ZIGZAG 워드마크가 놓입니다. 사진이 있는 스페이스는 사진을 그대로 유지하고, 개인 정보 보호 창은 단색 페이지를 유지합니다. 사이드바와 페이지 사이에 선이 없고, 공간 사이를 스와이프하면 창 전체의 색이 다음 공간의 색으로 자연스럽게 바뀌며, 빈 페이지의 워드마크는 제자리에서 바뀝니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 페이지를 핀치하여 모든 탭을 보는 동작이 이제 설정 › 탭의 ‘핀치하여 모든 탭 보기’ 설정이 되었고, 기본값은 꺼짐입니다. 트랙패드에서도 터치스크린과 똑같이 작동합니다. 이전에는 터치스크린에서만, 항상 작동했습니다. ([#658](https://github.com/ZigaoWang/zigzag/issues/658))
- 분할 보기에서 페이지 위의 막대를 치울 수 있습니다. 설정 › 탭에서 ‘분할된 페이지 위에 막대 표시’를 끄면 각 페이지가 맨 위까지 차고, 페이지 위쪽을 가리키면 그 페이지의 막대가 위에 내려옵니다. 기본값은 이전처럼 켜짐입니다. ([#659](https://github.com/ZigaoWang/zigzag/issues/659))
- 확장 프로그램의 키보드 단축키를 바꿀 수 있습니다. 설정 › 단축키의 ‘확장 프로그램’ 아래에 각 확장 프로그램의 명령이 나와 새 키를 지정하거나, 지우거나, 확장 프로그램 원래 키로 되돌릴 수 있고, 설정 › 확장 프로그램의 각 확장 프로그램 상자에서도 바로 갈 수 있습니다. 다른 명령이 이미 쓰는 키는 어느 명령인지 알려 주며 거절합니다. Firefox 부가 기능은 `commands.update`로 자신의 단축키를 바꿀 수 있습니다. ([#660](https://github.com/ZigaoWang/zigzag/issues/660))
- 사이드바에서 스페이스를 스와이프할 때, 손을 떼면 스페이스가 바뀌는 지점을 손가락이 지나가면 Force Touch 트랙패드가 부드럽게 한 번 탭하고, 그 아래로 다시 돌아가면 한 번 더 탭합니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 설정이 내 항목 목록처럼 읽히도록 바뀌었습니다. 모양, 탭, 일반의 설정이 사이드바, 백그라운드 탭, 내 데이터 같은 간단한 제목 아래로 묶이고, 빈 목록은 어떻게 채워지는지 한 줄로 알려 줍니다. 스페이스와 프로필은 사이트 검색처럼 각각을 클릭해 편집하는 타일로 보여 줍니다.
- 프로필 메뉴와 설정 › 프로필에서 프로필 이미지가 이름의 첫 글자가 들어간 사각형 대신 프로필 색상의 사람 윤곽으로 표시됩니다.
- 탭 개요에서 카드의 ×가 더 또렷한 ×가 있는 작은 원형 버튼으로 바뀌어 밝은 페이지와 어두운 페이지 모두에서 잘 보이며, 포인터를 올리면 강조됩니다.
- 미니 플레이어의 컨트롤이 Mac의 PIP 모드처럼 더 차분해지고 어떤 비디오 위에서도 잘 보입니다. 부드러운 그림자를 두른 흰색 기호는 크기와 굵기가 맞춰졌고, 타임라인은 포인터를 올리면 조금 두꺼워지며, 사이트 이름은 다 들어갈 때만 보입니다. 사이드바에 고정하면 카드에는 비디오 컨트롤만 사이드바 버튼과 같은 크기로 남습니다. 지금 재생 중 행의 제목은 탭처럼 버튼 앞에서 흐려지고, 도움말에서 전체를 읽을 수 있습니다. ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 종료하기 전에 묻는 시트가 작은 카드로 바뀌었습니다. 위에 Zigzag 아이콘이 있고, 그 아래에 질문과 이후에 일어날 일이 가운데 정렬되며, 취소와 종료가 나란히 놓입니다.
- 탭을 전환할 때 더 이상 페이지가 그려질 때까지 기다리지 않습니다. 탭이 떠날 때의 모습 그대로 바로 나타나고, 준비되는 대로 실제 페이지로 바뀌어 무거운 페이지 사이를 오가도 부드럽습니다.
- 사이드바에 고정한 미니 플레이어가 비디오 모양에 맞춰 16:9부터 정사각형까지의 모양이 되므로, 세로 비디오가 더 이상 넓은 검은 상자 안에 놓이지 않습니다. 그 아래의 지금 재생 중 행은 플레이어의 캡션이 되어 사이트, 제목, 음량을 보여 주며, 일시 정지, 사이드바에서 분리, 닫기는 플레이어에만 있습니다. ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 소리와 함께 비디오가 재생 중인 탭을 떠나면 미니 플레이어가 그 순간, 매번, 비디오의 이미지가 이미 들어간 채로 나타납니다. 나타나는 위치는 언제나 설정 › 탭 › 미니 플레이어에서 고른 대로 띄우기 또는 사이드바입니다. 위치를 바꾸는 것은 이 설정과 플레이어나 지금 재생 중 행의 고정 버튼뿐입니다. 플레이어를 사이드바 위로 드래그해도 더 이상 고정되지 않고, 고정된 비디오는 더 이상 밖으로 드래그되지 않습니다. 사이드바가 가려져 있거나 비디오를 보여 주기에 너무 낮으면 행 안에 숨지 않고 떠 있으며, 최소화하거나 닫았던 플레이어도 비디오가 재생되는 동안 그 탭을 다음에 떠날 때 다시 나타납니다. ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 사이트 제어의 사용자 에이전트가 기본값이 보내는 것을 기본값 (Safari 27.3)처럼 보여 주고, 같은 것을 보내게 되는 Safari와 Safari (최신)은 표시하지 않습니다. 설정에도 같은 메뉴가 표시됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#724](https://github.com/ZigaoWang/zigzag/pull/724))
- 종료 전 확인 시트가 macOS 경고와 같은 크기가 되었습니다. 아이콘은 더 작고, 글자는 평소 크기이며, 아이콘, 글자, 버튼 주위의 여백이 같습니다.
- 캡처 후 이미지 자체가 원래 모양 그대로 더 크게 페이지 모서리에 나타나고, 잠시 복사됨이 표시됩니다. 포인터를 올리면 복사와 저장이 나타나고 위쪽 모서리에 닫기와 공유가 있습니다. 이전처럼 다른 앱으로 드래그할 수 있습니다. 드래그하면 실제 파일이 되므로 터미널, 채팅 앱, 업로드 필드에서도 받을 수 있습니다. 드래그해도 더 이상 사라지지 않습니다.
- 사이트의 알림, 질문, 로그인 시트에서 제목 위와 버튼 아래의 여백이 같아지고, 메시지가 제목과 나란히 정렬됩니다.
- AI 앱이 사이트 로그인을 요청하는 카드에서 무엇이 복사되는지 보통 읽기 크기로 설명합니다.
- 스페이스 규칙 시트에서 '일치 방식' 메뉴가 다른 컨트롤과 같은 가장자리에서 시작하고, 도움말 버튼이 그 뒤에 옵니다.
- 아직 누를 수 없는 주 버튼(필드를 채우기 전의 '추가' 등)이 흐린 색 대신 라이트와 다크 모드 모두에서 같은 평범한 회색 버튼으로 표시됩니다.
- '휴대폰에서 열기'의 QR 코드가 여백이 있는 둥근 흰색 판 위에 놓여, 다크 모드에서 딱딱한 흰 사각형으로 보이지 않습니다.
- 페이지 위에 뜨는 스크립트 알림에서 두 줄짜리 제목이 아이콘 옆 가운데에 놓입니다.
- '페이지 고정'이나 파일 유형 시트처럼 스위치가 있는 시트에서 스위치의 레이블이 다른 필드와 메뉴를 레이블에서 멀리 밀어내지 않습니다.
- '문제 보고'에서 보고서를 보내는 네 가지 방법이 클릭할 수 있는 행으로 표시되고, 각각 무엇을 하는지 한 줄로 설명합니다. 보고서에 담기는 내용을 알려 주는 안내도 짧아졌습니다.
- '사용자 에이전트 직접 지정' 시트가 에이전트 전체를 몇 줄로 줄바꿈해 보여 주고, 다른 시트처럼 제목에 아이콘이 붙습니다. Return 키로 계속 적용할 수 있습니다.
- 페이지 크기 시트에서 너비와 높이가 나란히 놓이고, 각 필드는 크기에 필요한 만큼의 너비입니다.
- 가져오기 윈도우에서 각 브라우저의 아이콘과 이름이 위의 제목과 나란히 정렬되고, 선택한 행의 색만 그 바깥으로 이어집니다.
- 설정 › 다운로드에서 규칙과 파일 유형의 스위치와 변경 버튼이 목록 가장자리에 닿고, 삭제는 포인터를 올리면 그 앞에 나타납니다. '규칙은 위에서부터 실행됨'은 규칙이 두 개 이상일 때만 표시됩니다.
- 잠깐 '복사됨'이나 '지워짐'을 표시하는 버튼이 회색으로 바뀌지 않고 평소 모습을 유지합니다. 그동안의 클릭은 여전히 아무 동작도 하지 않습니다.
- 설정 › 확장 프로그램에 설치된 것이 없으면 가운데에 안내가 표시됩니다. '아직 확장 프로그램이 없습니다', 찾을 수 있는 곳, 확장 프로그램 받기, 그 아래 파일에서 설치.
- 설정에서 빈 목록의 안내 문장(사이트 권한 아래 등)이 행 설명과 같은 작은 보조 글자로 표시됩니다.
- '앱으로 설치'가 빈 공간의 로딩 표시 대신 사이트 아이콘이나 첫 글자를 바로 보여 주고, 사이트의 큰 아이콘이 로드되면 그것으로 바꿉니다.
- 스크립트 알림의 닫기 버튼이 한 줄짜리 알림에서는 가운데에, 더 긴 알림에서는 제목의 첫 줄에 놓입니다.
- 규칙의 패턴이나 북마크 이름처럼 선택에 따라 힌트가 바뀌는 필드도 다른 필드와 같은 연한 색으로 힌트를 표시합니다.
- 글자가 있는 버튼은 크기와 상관없이 모두 양 끝이 둥근 같은 모양이 되었습니다. 종료 확인, 시작 가이드, 업데이트 카드의 재시동 등 둥근 사각형이던 버튼도 포함됩니다.

### 수정 사항
- 주소 막대가 자동 숨기기일 때, 막대가 제자리를 찾거나 창 맨 위의 포인터나 ⌘L로 돌아올 때 멈춘 포인터 아래에서 페이지가 튀지 않습니다. 페이지가 그만큼 스크롤되어 가리키던 것이 그 자리에 남습니다. 페이지 맨 위처럼 페이지가 움직이는 경우에도 사이트의 호버, 포인터 모양, 아래쪽 링크 주소가 포인터를 움직이지 않아도 바로 따라옵니다. [Kronight](https://github.com/Kronight) 님께 감사드립니다. ([#645](https://github.com/ZigaoWang/zigzag/issues/645))
- Zigzag가 확장 프로그램의 API에 추가하는 상수(`chrome.scripting.ExecutionWorld` 등)가 확장 프로그램이 실행되는 동안 계속 남아 있습니다. 이전에는 일부 시작 시 Bitwarden의 백그라운드가 이를 찾지 못해 페이지에 스크립트를 추가하기 전에 멈췄습니다. ([#638](https://github.com/ZigaoWang/zigzag/issues/638))
- 설정의 다운로드 저장 위치 메뉴에서 Finder 아이콘은 이제 폴더에만 표시됩니다(Safari와 같음). 다운로드와 직접 고른 폴더가 Finder 이름으로 나오고, 아이콘 없는 매번 묻기, 구분선 아래 폴더 선택…이 이어집니다. 이전에는 매번 묻기와 폴더 선택…에 지구본이 있었습니다.
- 언어를 고른 뒤 나오는 시트에서 취소를 누르면 Zigzag는 지금 언어를 유지하고 메뉴도 다시 그 언어를 보여 줍니다. 나중에를 누르면 다음에 Zigzag를 열 때 바뀝니다. 이전에는 취소해도 다음 실행 때 언어가 바뀌었습니다.
- GitHub처럼 이동할 때마다 스스로 주소를 바꾸는 사이트에서 스와이프로 이전 페이지로 돌아가면 이름만이 아니라 그 페이지의 그림이 다시 보입니다. 아직 그림이 없는 페이지는 밀려 들어오는 동안 아이콘과 이름이 보이는 곳에 있고, GitHub 같은 어두운 아이콘도 어두운 이름 패널에서 잘 보입니다. ([#625](https://github.com/ZigaoWang/zigzag/issues/625))
- SingleFile 같은 확장 프로그램으로 저장한 페이지가 끝까지 다운로드됩니다. 이전에는 저장이 0KB에서 멈추고 확장 프로그램이 계속 기다릴 수 있었습니다. ([#623](https://github.com/ZigaoWang/zigzag/issues/623))
- Tencent Meeting 없이 wemeet: 링크를 클릭할 때처럼, Mac에 없는 앱의 링크를 클릭하면 Safari처럼 페이지 위에 그렇게 알려 줍니다. 탭, Zigzag Mini, 설치한 앱 모두에서 알려 줍니다. 이전에는 클릭해도 아무 일도 일어나지 않았습니다. 페이지가 스스로 그런 링크로 이동할 때는 여전히 아무것도 표시되지 않습니다. ([#609](https://github.com/ZigaoWang/zigzag/issues/609))
- 영어 페이지가 메뉴와 버튼 때문에 다른 언어에서 번역하라고 제안되지 않습니다. CloudKit 콘솔은 네덜란드어라고 표시되었습니다. Safari와 Chrome처럼 Zigzag는 페이지가 밝힌 언어를 따르고, 판단할 만큼 문장이 있을 때만 본문을 읽습니다.
- 화면 가장자리에서 사이드바 표시가 켜져 있으면, Zigzag Mini나 설치한 앱이 앞에 있을 때도 다른 앱 위에서처럼 가장자리에서 사이드바가 나옵니다. 이전에는 아무 일도 일어나지 않았습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#613](https://github.com/ZigaoWang/zigzag/issues/613))
- Mac에 있는 Markdown 파일에서 Mac의 다른 파일로 가는 링크를 클릭하면 그 파일이 열리고, 뒤로와 앞으로로 두 페이지를 다시 볼 수 있습니다. 이전에는 클릭해도 아무 일도 일어나지 않았습니다. ([#594](https://github.com/ZigaoWang/zigzag/issues/594))
- Dark Reader의 ‘시스템 색상 구성 사용’이 Mac을 따릅니다. 확장 프로그램의 팝업이 Mac 대신 윈도우의 스페이스에 따라 라이트나 다크로 표시되어, Dark Reader가 다크 모드인 Mac을 라이트로 판단했습니다. 이제 탭 안의 확장 프로그램 페이지처럼 Mac을 따릅니다. Dark Reader가 페이지의 프레임에 보내는 메시지도 이제 도착합니다. ([#593](https://github.com/ZigaoWang/zigzag/issues/593))
- 이제 사이트가 페이지의 window에 있는 이름으로 Zigzag를 구별할 수 없습니다. 알림, 전체 화면, 미니 플레이어의 이전과 다음, 패스키, 루프백 호출을 위한 Zigzag 스크립트가 `__zigzagNotification` 같은 이름과 심볼을 그곳에 남겼지만, 이제는 아무것도 남기지 않습니다. ([#591](https://github.com/ZigaoWang/zigzag/issues/591))
- 페이지 왼쪽 아래의 링크 주소가 그 아래 링크를 누르는 클릭을 더 이상 가로채지 않습니다. 클릭은 페이지에 전달되고, 포인터가 위에 있는 동안 주소는 흐려집니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#592](https://github.com/ZigaoWang/zigzag/issues/592), [#599](https://github.com/ZigaoWang/zigzag/pull/599))
- 로딩 줄은 이제 페이지가 실제로 진행될 때만 움직입니다. 응답을 멈춘 사이트에서는 끝을 향해 슬금슬금 나아가지 않고 그 자리에 멈추며, 아무것도 도착하지 않는 동안에는 줄이 은은하게 흐려졌다 밝아집니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#548](https://github.com/ZigaoWang/zigzag/issues/548), [#575](https://github.com/ZigaoWang/zigzag/pull/575))
- 탭을 닫거나 탭이 잠자기 상태가 될 때 macOS의 스크린 타임이 페이지를 놓아주는 데 문제가 생기면 Zigzag가 가끔 종료되던 문제가 더 이상 발생하지 않습니다.
- 연결되지 않은 디스크에 있는 설치된 앱이 설정 › 일반 › 설치된 앱에 ‘연결되지 않은 디스크에 있음’으로 표시된 채 남아 있고, 디스크가 다시 연결되면 바로 다시 사용할 수 있습니다. 이전에는 앱을 열 때까지 도구 막대 선택과 함께 목록에서 사라졌습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#574](https://github.com/ZigaoWang/zigzag/issues/574))
- 저장할 수 없는 다운로드에 ‘완료되지 않음’만이 아니라 어떤 폴더 때문인지와 그 이유가 표시됩니다. ‘다운로드’ 폴더가 연결되지 않은 디스크에 있거나, 더 이상 없거나, 폴더가 아니거나, 읽기 전용인 경우입니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#588](https://github.com/ZigaoWang/zigzag/issues/588), [#597](https://github.com/ZigaoWang/zigzag/pull/597))
- 뒤로/앞으로 쓸어넘기기가 더 차분해 보이고 더 이상 멈춘 채로 남지 않습니다. 화살표는 페이지 가장자리 바로 안쪽에 놓이는 둥근 버블로 바뀌어 사이드바나 페이지 가장자리에서 잘리지 않으며, 쓸어넘기는 동안 가운데부터 채워집니다. 쓸어넘기기를 시작할 때 페이지가 손가락을 그대로 따라옵니다. 버블이 채워진 상태로 손가락을 뗐는데 Mac이 이를 놓쳐도 다음에 트랙패드를 만질 때 이동이 이루어지며 화면에 남아 있지 않습니다. 뒤로 간 직후 스크롤해도 이전 페이지가 잠깐 보이지 않습니다. ([#579](https://github.com/ZigaoWang/zigzag/issues/579))
- 터치 디스플레이에서 쓸어넘기기는 iPad처럼 시작한 방향을 유지합니다. 옆으로 쓸어넘겨도 페이지가 위아래로 스크롤되지 않으며, 한 손가락이 이미 움직이는 중에 다른 손가락이 닿아도 두 손가락으로 뒤로 또는 앞으로 이동합니다. 위나 아래로 시작한 쓸어넘기기는 계속 스크롤됩니다. ([#581](https://github.com/ZigaoWang/zigzag/issues/581))
- 도중에 멈춘 다운로드는 다운로드 패널과 ‘다운로드’ 버튼의 링에, 멈추기 0.25초 전의 값이 아니라 실제로 도달한 진행 상황을 보여 줍니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#571](https://github.com/ZigaoWang/zigzag/issues/571), [#580](https://github.com/ZigaoWang/zigzag/pull/580))
- 다른 Mac이 폴더나 스페이스를 제거하는 순간 그 폴더에 넣거나 그 스페이스에 고정한 탭이 두 Mac 모두에서 사라지지 않습니다. 스페이스의 맨 위나 첫 번째 스페이스에 남습니다.
- 화면 가장자리에서 여는 사이드바 옆에 나온 페이지를 클릭한 상태에서, 메뉴 막대의 탭 및 스페이스 항목(예: 다음 탭)이 그 페이지가 속한 윈도우의 탭에 적용됩니다. 키보드 단축키는 이미 그렇게 동작했습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#558](https://github.com/ZigaoWang/zigzag/issues/558), [#573](https://github.com/ZigaoWang/zigzag/pull/573))
- 120Hz 디스플레이에서 60fps 근처로 묶인 페이지를 그 상태에서 다시 측정합니다. 무거운 bilibili 홈페이지처럼 묶였을 때 최대 주사율보다 스크롤이 더 느린 페이지는 스크롤을 멈추면 최대 주사율로 돌아가고 다시 묶이지 않습니다. 제보해 주신 [Kronight](https://github.com/Kronight) 님께 감사드립니다. ([#602](https://github.com/ZigaoWang/zigzag/issues/602))
- 다운로드 패널이 열려 있는 동안 파일이 이동되거나 삭제되어도 다시 열지 않고 알아차립니다. 해당 행에는 '이동되었거나 삭제됨'이 표시되고 버튼으로 다시 다운로드할 수 있습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#616](https://github.com/ZigaoWang/zigzag/pull/616))
- AI 앱의 탭 목록에 Zigzag에서 연 파일이나 설정, 방문 기록 같은 Zigzag 자체 페이지가 더 이상 나타나지 않습니다. 파일의 주소에 Mac의 사용자 이름과 폴더가 드러났습니다. AI 앱에는 웹사이트만 보입니다. ([#633](https://github.com/ZigaoWang/zigzag/issues/633))
- 시작하기 카드가 Zigzag Mini와 스페이스 편집기 아래에 가려지지 않고 그 옆으로 옮겨 갑니다. 건너뛰기는 매번 바로 다음 단계로 가며 아직 보지 않은 단계까지 건너뛰지 않고, 브라우징 시작은 포인터를 올려도 스페이스의 색을 유지합니다.
- 메모리가 부족할 때처럼 macOS가 빈 스페이스를 그리는 페이지를 종료해도 ZIGZAG 워드마크가 다시 표시됩니다.
- 앞뒤로 쓸어넘기기: 큰 디스플레이에서도 탭이 마지막 여섯 페이지의 그림을 유지하고, 웹 앱은 클릭하고 스크롤할 때마다 페이지 전체를 그림으로 찍지 않습니다. 훑어보기 문서와 파일 페이지는 파일 막대를 포함해 보이던 그대로 찍히고, 로드에 10초 넘게 걸리는 페이지도 도착할 때까지 그림이 유지됩니다. 동작 줄이기가 켜져 있을 때 클릭이 떠난 페이지에 닿지 않으며, 쓸어넘기기 배지의 이름이 가운데에 놓입니다.
- reddit처럼 전체를 다시 불러오지 않고 페이지를 바꾸는 사이트에서 뒤로 및 앞으로 이동하면 이동한 페이지가 표시됩니다. 스와이프 이미지는 사이트가 페이지를 그릴 때까지 최대 1초 동안 유지되고, 링크와 방문 기록을 직접 처리하는 사이트에서도 주소 막대가 따라갑니다. ([#611](https://github.com/ZigaoWang/zigzag/issues/611))
- Firefox 버전의 uBlock Origin이 끝까지 시작됩니다. 이제 Zigzag가 부가 기능이 사이트에 스크립트를 추가하는 Firefox의 방식을 지원하며, uBlock은 이를 사이트별 필터에 사용합니다. 또 Zigzag가 일치시킬 수 없는 링크를 지정한 메뉴 항목도 거부하지 않고 유지합니다. 이전에는 백그라운드가 중간에 멈춰 팝업과 대시보드가 비어 있었습니다. [farfromrefug](https://github.com/farfromrefug) 님께 감사드립니다. ([#629](https://github.com/ZigaoWang/zigzag/issues/629))
- 이 Mac의 앱에서 추가한 암호 관리자의 Safari 확장 프로그램도 암호 관리자로 인식됩니다. Dashlane, 1Password, Bitwarden 등이 켜져 있으면 Chrome 확장 프로그램과 마찬가지로 Zigzag가 자동 입력과 저장 제안을 멈춥니다. 찾아 주신 [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#632](https://github.com/ZigaoWang/zigzag/issues/632))
- 확장 프로그램이 설정한 프록시는 이제 그 확장 프로그램을 끄거나 제거하는 즉시, 아직 시작되지 않았더라도 해제됩니다. 이전에는 Zigzag를 다시 시작할 때까지 페이지가 계속 그 프록시를 거쳤습니다. ([#647](https://github.com/ZigaoWang/zigzag/issues/647))
- Zigzag가 WebKit이나 macOS의 다른 부분의 응답을 기다리는 동안의 멈춤이 이제 도움말 › 문제 보고에 기록되며, 끝나지 않는 멈춤도 3초 후에 기록되어 강제 종료한 경우도 남습니다. 이전에는 Zigzag가 할 일을 기다리는 것으로 여겨져 빠졌습니다. ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 확장 프로그램이 여러 개 켜져 있을 때 탭을 열거나 전환하거나 불러올 때마다 Zigzag가 확장 프로그램 설정을 확인하면서 디스크의 확장 프로그램 폴더에 접근하지 않습니다. 이 때문에 윈도우가 멈출 수 있었습니다. ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 탭에서 PowerPoint 파일을 열어도 Zigzag가 멈추지 않습니다. Quick Look이 슬라이드를 별도의 프로세스에서 그리고, 보여 줄 수 없는 문서는 탭을 비워 두지 않고 몇 초 안에 그렇다고 알려 줍니다. ([#652](https://github.com/ZigaoWang/zigzag/issues/652))
- 사용하는 동안 Zigzag가 메인 스레드에서 하는 디스크 작업이 줄었습니다. 사이드바는 이미 찾아본 고정된 페이지의 아이콘을 디스크에서 다시 찾지 않고, 스페이스와 고정된 탭은 백그라운드에서 저장되며, 닫은 탭의 그림은 백그라운드에서 삭제되고, 다운로드 패널은 업데이트할 때마다 각 파일을 여러 번이 아니라 한 번만 확인합니다. 다운로드 목록과 뷰어에서 저장한 PDF도 백그라운드에서 기록됩니다. ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 사이트 제어의 보안 연결에서 모든 https 페이지의 인증서를 열 수 있습니다. linux.do 같은 Discourse 포럼처럼 서비스 워커가 제공하는 사이트에서도 WebKit에 인증서가 없으면 Zigzag가 사이트에 요청하고, 가져오지 못하면 그렇다고 알려 줍니다. ([#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 사이트 제어 등 Zigzag 패널 위에 포인터가 있을 때, 그 아래에 있는 즐겨찾기 제목이나 페이지 링크의 도움말과 호버가 더 이상 패널 위로 나타나지 않습니다. ([#655](https://github.com/ZigaoWang/zigzag/issues/655))
- 파일을 늦게 보내는 사이트에서 다운로드를 클릭하면 바로 다운로드 패널에 ‘시작하는 중…’으로 표시되고, 시작하는 동안 다시 클릭해도 파일을 두 번 받지 않고 그 다운로드를 보여 줍니다. 매번 묻기에서는 저장 시트가 클릭한 윈도우에 맨 앞으로 열립니다. ([#648](https://github.com/ZigaoWang/zigzag/issues/648))
- Mac의 메모리가 부족할 때처럼 페이지가 바쁜 중에 스스로 잠드는 탭도 페이지의 sessionStorage를 유지합니다. 그래서 Microsoft 365처럼 로그인을 그곳에 두는 사이트가 돌아왔을 때 다시 로그인하라고 하지 않습니다. 끝까지 함께해 준 [retorquere](https://github.com/retorquere)님께 감사드립니다. ([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 탭이 많은 상태로 Zigzag를 열면 탭의 뒤로 및 앞으로 목록, 그림, 아이콘을 백그라운드에서 읽고, 새 탭은 가질 수 없는 그림을 더 이상 디스크에서 찾지 않으며, 명령 막대에 아무것도 입력하지 않았을 때의 기록도 백그라운드에서 읽습니다. 세션 쿠키와 sessionStorage도 백그라운드에서 저장되며, 종료할 때는 여전히 마지막 저장을 기다립니다. ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 다운로드 이름이 더 안정적입니다. 대소문자만 다른 두 이름은 대소문자를 구분하지 않는 디스크의 Mac에서 각자 다른 이름을 받고, 디스크에 너무 긴 이름은 확장자를 남긴 채 줄어들며, 점으로 시작하는 이름은 사이트가 숨김 파일을 남기지 못하도록 점 없이 저장됩니다. 확장 프로그램의 덮어쓰기가 기존 항목을 바꿀 수 없으면 다운로드 폴더가 아니라 그 옆에 저장됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#635](https://github.com/ZigaoWang/zigzag/issues/635))
- 밝은 윈도우에서 어두운 페이지를 켜면 PDF 위의 제목이 어두운 바탕에 어둡게가 아니라 페이지 주변의 어두운 색 위에 밝게 보이고, PDF 막대의 버튼은 고르게 배치되며 켜진 버튼은 둥글고 옆 버튼과 떨어져 있습니다. ([#657](https://github.com/ZigaoWang/zigzag/issues/657))
- 이 사이트에 대한 추가 설정의 호환성 모드가 꺼져 있을 때 언제 쓰는지 알려 줍니다. 인증서 페이지는 확인 중일 때와 인증서를 가져오지 못했을 때도 표시를 보여 주어 글자가 제자리에 있습니다. ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 사이트 제어의 확장 프로그램 격자가 텍스트의 양쪽 가장자리에 맞춰집니다. 인증서를 가져오지 못하면 다시 시도할 수 있고, 다운로드는 파일이 오기 시작한 뒤에 일시 정지를 보여 주며, 설정 › 개발자의 신뢰한 인증서는 비어 있을 때 아직 없다고 알려 줍니다. ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 설정 › 개발자에서 기능 플래그가 위 섹션과 같은 작은 제목이 되었고, 신뢰한 인증서 옆 버튼은 서버 추가…로 바뀌었습니다. ([#656](https://github.com/ZigaoWang/zigzag/issues/656))
- 매번 묻기에서 저장 시트를 취소해도 더 이상 빈 다운로드 패널이 열리지 않습니다. 저장할 곳을 고르기 전에는 아무것도 표시되지 않고, 취소한 다운로드는 아무것도 남기지 않습니다. ([#661](https://github.com/ZigaoWang/zigzag/issues/661))
- 설치한 앱의 윈도우에서 사이트 제어 버튼이 윈도우의 둥근 모서리를 따르고 패널이 그 아래에 맞춰 열리며, 링크 위에 포인터를 올렸을 때 나오는 주소도 페이지의 둥근 모서리에 고르게 자리합니다. ([#662](https://github.com/ZigaoWang/zigzag/issues/662))
- MacBook Air처럼 느린 Mac에서도 스페이스 사이를 스와이프하는 움직임이 더 안정적입니다. 창이 멈춰 있는 동안 양옆 스페이스를 미리 준비해 두어 스와이프의 첫 움직임은 옮기기만 하고, 빈 스페이스로 또는 빈 스페이스에서 손을 떼면 전환을 기다리지 않고 바로 이어서 움직입니다. ([#650](https://github.com/ZigaoWang/zigzag/issues/650))
- 스페이스 사이를 연달아 스와이프하면 iPhone처럼 한 번에 한 스페이스씩 이동합니다. 이전 스와이프가 아직 도착하는 중에 시작한 스와이프는 창이 있는 위치에서 이어받아 손가락이 움직인 방향으로 가며, 되돌아가지 않습니다. ([#663](https://github.com/ZigaoWang/zigzag/issues/663))
- 사이드바의 빈 곳을 클릭하면 ⌘A 등으로 선택한 탭의 선택이 해제됩니다. 탭이 열리거나 스크롤되지는 않습니다. Esc, 탭 하나 클릭, 스페이스 전환으로도 해제됩니다. ([#667](https://github.com/ZigaoWang/zigzag/issues/667))
- 북마크를 가져올 때 각 폴더의 순서가 브라우저나 파일과 똑같이 유지되고, 폴더도 원래 자리에 들어갑니다. 이름 없는 북마크는 이름 없이 남아, 북마크 막대에는 아이콘만, 메뉴와 북마크 페이지, 명령 막대에는 주소가 흐린 글씨로 표시됩니다. [farfromrefug](https://github.com/farfromrefug) 님께 감사드립니다. ([#630](https://github.com/ZigaoWang/zigzag/issues/630))
- macOS 26 이상에서 잠자기 상태가 되거나 재시작 후 돌아온 탭이 페이지 자신의 것뿐 아니라 거쳐 온 Microsoft 로그인 페이지 등 탭 안의 모든 사이트와 프레임의 sessionStorage를 유지합니다. 페이지가 바빠 응답하지 못할 때도 마찬가지라 Microsoft 365 같은 로그인이 유지됩니다. 끝까지 함께해 준 [retorquere](https://github.com/retorquere) 님께 감사드립니다. ([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 찾기 막대는 페이지에 일치하는 항목이 없으면 위아래 화살표를 흐리게 표시하고, 방문 기록이 비어 있는 동안에는 방문 기록 지우기를 누를 수 없습니다. ([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- ‘새로운 기능’의 ‘모든 릴리스 노트’처럼 대화상자 왼쪽의 조용한 버튼이 이제 오른쪽의 주 버튼과 같은 거리만큼 패널 가장자리에서 떨어져 있습니다. 설정 › 확장 프로그램은 불러오는 동안 빈 ‘설치됨’ 목록을 보여 주지 않으며, ‘문제 보고’는 보고서에 담기는 내용을 쉬운 문장으로 설명합니다. ([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- 소리를 재생하는 탭의 스피커가 이제 사이드바에서 × 바로 앞의 고정된 자리에 ×와 같은 모양으로 표시되며, 탭을 가리키거나 선택해도 움직이지 않습니다. 긴 제목은 일찍 끊기지 않고 스피커 바로 앞에서 흐려집니다. [OnurrUgur](https://github.com/OnurrUgur) 님께 감사드립니다. ([#669](https://github.com/ZigaoWang/zigzag/issues/669))
- 다운로드가 시작되면, ‘매번 묻기’에서 저장을 누른 뒤에도, 다운로드 패널이 다시 다운로드 버튼에서 나와 진행 상황을 보여 주며 파일을 열거나 Finder에서 보거나 취소할 수 있습니다. ([#674](https://github.com/ZigaoWang/zigzag/issues/674))
- 스페이스 사이를 끝까지 스와이프하고 손가락을 대고 있을 때도 즐겨찾기가 손을 뗀 뒤와 똑같이 보입니다. 절반을 넘으면 다음 스페이스의 라이트 또는 다크를 따르고, 그 스페이스에서 보고 있는 즐겨찾기가 현재 항목으로 표시됩니다. ([#682](https://github.com/ZigaoWang/zigzag/issues/682))
- 설정 › 탭 › Zigzag를 떠날 때 미니 플레이어 표시가 켜져 있을 때, 다른 앱을 클릭해도 창이 아직 보이는 동안에는(그 앱 옆이나 다른 디스플레이) 비디오가 미니 플레이어로 옮겨지지 않습니다. 창이 완전히 가려지거나, 최소화되거나, 숨겨지거나, 데스크탑이 전환되면 옮겨집니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#496](https://github.com/ZigaoWang/zigzag/issues/496), [#683](https://github.com/ZigaoWang/zigzag/issues/683))
- 사이드바 밖으로 끌었다가 원래 자리로 돌려놓은 탭은 위 탭 아래로 들어가지 않고 그 자리에 그대로 있습니다. 끌면서 탭을 다른 탭 아래에 넣으려면 이제 오른쪽으로 한 단계만큼 분명히 움직여야 하고, 놓기 전에 선이 들여쓰기되어 보입니다. ([#686](https://github.com/ZigaoWang/zigzag/issues/686))
- 규칙이 전달하는 링크가 이제 보낼 때 다운로드처럼 다운로드 버튼으로 날아갑니다. 전달한 파일의 다운로드 패널 행은 이제 파일을 열고 Finder에서 보여 주며, macOS가 지운 뒤에는 '이동되었거나 삭제됨'이라고 표시합니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#698](https://github.com/ZigaoWang/zigzag/issues/698), [#699](https://github.com/ZigaoWang/zigzag/issues/699))
- '특정 사이트에서'로 설정한 확장 프로그램이 요청했지만 접근할 수 없는 사이트를 보여 줍니다. '설정 › 확장 프로그램'의 '이 확장 프로그램이 원하는 사이트'에 사이트마다 '허용' 버튼과 함께 나열되고, 확장 프로그램 메뉴에는 '접근하려고 함'이 표시됩니다. '허용'은 그 사이트에 대해 확장 프로그램이 요청한 것만 줍니다. 이전에는 그 사이트로의 요청이 이유를 알 수 없이 실패했습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#688](https://github.com/ZigaoWang/zigzag/issues/688))
- ‘설정 › 탭 › Vim 키’가 켜져 있고 ‘설정 › 단축키’에서 ⌃J 및 ⌃K를 ‘다음 탭’과 ‘이전 탭’에도 지정했을 때, 명령 막대가 열려 있으면 이 키로 그 목록을 이동합니다. 이전에는 막대 뒤에서 탭이 바뀌었습니다. [Laughing0900](https://github.com/Laughing0900) 님께 감사드립니다. ([#567](https://github.com/ZigaoWang/zigzag/issues/567))
- 이제 추가하는 확장 프로그램은 Chrome과 같은 종류의 주소에서 실행되므로, Meta의 Muse 사이드 패널처럼 Chrome 확장 프로그램만 신뢰하는 사이트도 그 안에서 로드됩니다. 이미 있는 확장 프로그램은 기존 주소와 데이터를 그대로 유지합니다. ([#668](https://github.com/ZigaoWang/zigzag/issues/668))
- 이제 확장 프로그램을 제거하면 Chrome처럼 그 확장 프로그램이 저장한 데이터도 함께 제거되므로, 다시 추가하면 처음 상태로 시작합니다. ([#668](https://github.com/ZigaoWang/zigzag/issues/668))
- 확장 프로그램을 사용하던 프로필을 제거한 뒤 클릭하거나 입력하거나 다운로드가 바뀔 때 Zigzag가 종료되지 않습니다. ([#694](https://github.com/ZigaoWang/zigzag/issues/694))
- 설정 › 탭 › Zigzag를 떠날 때 미니 플레이어 표시가 켜져 있을 때, 비디오의 창이 보이지만 클릭하지 않은 채로 Zigzag로 돌아오면(가리던 앱이 종료되거나 다른 Zigzag 창이 비켜났을 때 등) 비디오와 페이지가 탭으로 돌아옵니다. 이전에는 클릭할 때까지 비디오가 미니 플레이어에 남고 창이 검은색으로 남았습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#690](https://github.com/ZigaoWang/zigzag/issues/690))
- 하루 종일 써도 Zigzag가 메모리를 덜 씁니다. 닫은 탭이 페이지를 완전히 놓아주어, 예전처럼 탭마다 1MB 넘게 남지 않습니다. Zigzag가 보관하는 탭과 페이지의 그림도 한도 안에 머물고, Mac의 메모리가 부족하거나 Zigzag가 한동안 백그라운드에 있으면 놓아줍니다. ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 스페이스 전환, 탭 닫기, 사이드바의 긴 탭 목록 스크롤이 매끄럽게 유지됩니다. 사이드바가 매번 새 행을 만들지 않고 기존 행을 다시 사용합니다. ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 주소 막대가 자동으로 가리기가 아닐 때 페이지를 스크롤하는 데 Mac이 하는 일이 줄었습니다. 숨지 않는 막대를 위해 Zigzag가 페이지의 스크롤을 하나하나 따라가지 않습니다. ([#651](https://github.com/ZigaoWang/zigzag/issues/651))
- 밝은 투명 스페이스와 어두운 투명 스페이스 사이를 쓸어넘길 때 윈도우의 유리가 중간에 짙은 회색에서 밝은 회색으로 갑자기 바뀌지 않습니다. 그 위의 색처럼 손가락을 따라 한쪽에서 다른 쪽으로 자연스럽게 섞이며, 스페이스를 전환할 때도 마찬가지입니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 밝은 스페이스와 어두운 스페이스 사이를 쓸어넘기다 손을 뗄 때 사이드바의 버튼과 주소가 한 프레임 동안 이전 모습으로 보이지 않습니다. 윈도우가 같은 모습이 될 때까지 손가락 아래에서의 모습을 유지하고, 그 상태에서 다시 나타납니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 프록시를 거쳐 페이지를 불러올 수 없을 때 오류 페이지에 어떤 프록시인지 표시됩니다. Clash나 Surge처럼 Mac에서 실행 중인 프록시 앱이면 그 주소를, 확장 프로그램이 설정한 프록시면 그 이름을 보여 줍니다. 프록시가 연결을 끊어도 더 이상 오프라인이나 주소 오타로 표시되지 않고, Mac의 예외 목록에 있는 사이트는 프록시 탓으로 표시되지 않으며, 페이지는 프록시를 끄는 대신 프록시 앱이 실행 중인지 확인하라고 안내합니다. 확장 프로그램이 설정한 프록시가 암호를 요청하면 이제 Chrome처럼 물어보고, SwitchyOmega의 자동 전환처럼 Zigzag가 아직 사용할 수 없는 종류의 프록시를 설정한 확장 프로그램은 이름이 표시됩니다. 도움말 › 문제 보고에 켜져 있는 프록시가 들어갑니다. ([#697](https://github.com/ZigaoWang/zigzag/issues/697))
- Microsoft 365, Azure DevOps처럼 세션 쿠키에 기대는 로그인이, Zigzag가 여러 사이트의 세션 쿠키를 쌓은 뒤에도 재시작 후 유지됩니다. 다음 실행을 위해 보관하는 양을 넘으면 이전처럼 이름순으로 앞선 것이 아니라 사이트가 가장 최근에 설정한 것이 남습니다. 이전에는 Microsoft 로그인이 빠질 수 있었습니다. 도움말 › 문제 보고에도 종료할 때 보관한 것과 실행할 때 되돌린 것이 나옵니다. [retorquere](https://github.com/retorquere)님께 감사드립니다. ([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- 스페이스 사이를 쓸어넘길 때 주소가 탭처럼 자기 스페이스와 함께 미끄러집니다. 다가오는 스페이스는 자기 주소를 자기의 밝은 모드나 어두운 모드로 데려오므로, 주소가 번쩍이거나 비거나 중간에 바뀌지 않습니다. 버튼, 점, 즐겨찾기는 제자리에 머물며 손가락을 따라 새 스페이스의 밝은 모드나 어두운 모드로 바뀌고, 탭이 도착할 때 끝나며 그 뒤에 바뀌지 않습니다. 전에 보던 페이지가 있는 스페이스에 도착할 때 쓸어넘기기가 잠깐 멈추지 않습니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- Safari 26 이전 버전이 있는 Mac에서 Slack에 로그인할 때 브라우저가 지원되지 않는다는 메시지가 더 이상 나오지 않습니다. Slack이 그 버전들을 거부하므로 이제 Slack 페이지에는 Zigzag가 Safari 26이라고 알립니다. [Br04lkv4m](https://github.com/Br04lkv4m) 님께 감사드립니다. ([#708](https://github.com/ZigaoWang/zigzag/issues/708))
- 페이지에서 ⌘←와 ⌘→가 GitHub 등 여러 사이트에서 두 페이지씩 이동하던 문제를 고쳐, 다시 한 페이지씩 뒤로 또는 앞으로 갑니다. 이 키를 직접 쓰는 페이지에서는 Safari처럼 페이지가 키를 받습니다. [henrikbroselid](https://github.com/henrikbroselid) 님께 감사드립니다. ([#709](https://github.com/ZigaoWang/zigzag/issues/709))
- 설정 › 탭 › Zigzag를 떠날 때 미니 플레이어 표시가 켜져 있으면, 페이지 밖으로 완전히 스크롤한 비디오가 이제 다른 앱으로 전환할 때 창이 아직 보이더라도 미니 플레이어로 옮겨집니다. 절반이 아직 보이면 페이지에 남습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#691](https://github.com/ZigaoWang/zigzag/issues/691))
- 환영 윈도우의 ‘데이터 가져오기’는 Mac에서 다른 브라우저를 찾지 못하면 암호, 책갈피 또는 Safari 내보내기 파일을 위한 ‘파일 선택…’을 보여 주며, Mac이 라이트와 다크 사이를 전환해도 체크박스 색이 유지됩니다. ([#675](https://github.com/ZigaoWang/zigzag/issues/675))
- 스페이스를 쓸어넘기다 손을 뗄 때 더 이상 깜빡이지 않습니다. 윈도우의 색이 잠깐 멈췄다가 건너뛰지 않고, 손가락이 놓은 곳에서 새 스페이스의 색으로 이어집니다. 밝은 투명 스페이스와 어두운 투명 스페이스 사이에서 도착한 직후나 다음 쓸어넘기기가 시작될 때 유리가 갑자기 바뀌지 않습니다. 끝까지 쓸어넘긴 채로 있다가 손을 떼도 주소 막대, 버튼, 스페이스 점이 잠깐 이전 스페이스의 밝은 모드나 어두운 모드로 보이지 않습니다. 그리고 잠자기 상태였던 탭에 도착하면 먼저 비지 않고 페이지가 돌아올 때까지 그 화면을 유지합니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 어두운 투명 스페이스에서 윈도우나 사이드바를 크게 해도 새로 늘어난 부분에 젖빛 효과가 빠지지 않습니다. 그리고 페이지가 아직 로드 중인 스페이스로 쓸어넘긴 직후 다른 탭을 선택해도 첫 페이지의 이미지가 잠깐 위에 남지 않습니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- iCloud 동기화가 켜져 있으면 Zigzag가 브라우징하는 동안 동기화 상태를 디스크에 저장하는 횟수가 크게 줄었습니다. 이전에 macOS가 쓰기가 너무 많다며 한 베타 버전을 표시한 적이 있습니다.
- 열린 윈도우가 없을 때 설치한 웹 앱, Zigzag Mini, AppleScript 또는 AI 앱에서 링크를 새로운 윈도우로 열어도 Zigzag가 다음번을 위해 보관하던 탭이 더 이상 바뀌지 않습니다. 열린 윈도우가 없으면 이제 ⌘N처럼 저장된 윈도우를 먼저 다시 엽니다. Mac의 전원이 갑자기 꺼져 저장된 세션이 중간에 끊긴 경우에는 빈 윈도우 대신 Zigzag가 보관해 둔 이전 사본이 열립니다.
- 열린 고정된 탭을 탭 목록으로 드래그할 때(분할 보기 옆이나 위로), 사이드바에서 탭 위의 선 위에 그 행의 복사본이 더 이상 남아 그려지지 않습니다.
- 창 크기를 바꾼 뒤 스와이프를 시작해도 빈 스페이스의 ZIGZAG 워드마크가 잠깐 옆으로 튀지 않습니다. 또 스와이프하는 중에 클릭이나 단축키로 스페이스를 바꿔도 스페이스의 사진이 페이지 위에 남지 않습니다.
- 두 페이지를 나란히 보여 주는 스페이스로 쓸어넘겨 돌아갈 때 도착하는 순간 잠깐 멈추지 않습니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 스페이스 사이를 쓸어넘기다 손을 떼면 분할 보기의 페이지와 사이드바의 버튼, 스페이스 점, 즐겨찾기 색이 잠깐 멈추지 않고 부드럽게 계속 움직입니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 분할 보기 탭이 있는 스페이스로 또는 그곳에서 쓸어넘길 때, 한 페이지가 윈도우 전체로 늘어나지 않고 페이지들이 끝까지 나란히 보입니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 분할 보기에 고정된 탭, 즐겨찾기, 책갈피가 있을 때도 ⌘Z가 탭과 똑같이 작동합니다. 그 페이지를 닫거나 언로드해도 다른 페이지 옆으로 다시 돌아오고, Split View로 열기도 페이지를 열린 채로 남기지 않고 취소됩니다.
- Slack에서 Zigzag가 Safari 26으로 알리고 있는데도 사이트 제어의 사용자 에이전트가 기본값으로 표시되었습니다. 이제 이 행에 Safari 26과 그 이유가 표시되고, 설정 › 개인정보 보호 › 사이트 권한에도 나타나며, 메뉴의 Zigzag 기본값을 고르면 Zigzag의 사용자 에이전트를 대신 보냅니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#715](https://github.com/ZigaoWang/zigzag/issues/715))
- YouTube Shorts 같은 피드의 비디오가 떠 있거나 고정된 미니 플레이어로 옮겨져도 떠날 때의 클립에 그대로 머뭅니다. 윈도우보다 큰 비디오나 클립 단위로 맞춰지는 피드 안의 비디오를 보여 주려고 페이지를 스크롤하지 않으며, 고정할 때 페이지 크기가 조금씩 바뀌지도 않습니다. 페이지 위 막대가 없는 탭에서 돌아온 페이지가 두 가지 높이로 배치되지도 않습니다. ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 링크를 aria2 같은 서비스에 전달하는 다운로드 규칙이 Zigzag가 주소에서 추측했을 뿐인 파일 이름을 더 이상 보내지 않습니다. 그동안은 주소에 이름이 없는 파일이 UUID나 해시 이름으로 저장되었습니다. aria2의 out처럼 {filename}뿐인 매개변수는 이름이 추측일 때 빠지므로, 서비스는 사이트가 알려 주는 이름을 사용합니다. 사이트가 파일과 함께 보낸 이름은 그대로 전달되고, {referrer}처럼 값이 없는 토큰 하나뿐인 매개변수도 같은 방식으로 빠지며, 전달이 진행되는 동안 두 번 클릭한 다운로드는 한 번만 전달됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#714](https://github.com/ZigaoWang/zigzag/issues/714))
- 들리는 소리와 함께 재생 중인 비디오가 어떻게 시작되었든, 얼마나 짧든 탭을 처음 떠날 때부터 미니 플레이어로 따라옵니다. 링크나 썸네일에서 연 비디오도 더 이상 두 번째까지 기다리지 않습니다. 소리가 없는 클립, 음소거한 탭의 비디오, 떠났다가 바로 돌아온 탭에서는 미니 플레이어가 나타나지 않습니다. 지금 재생 중 행의 비디오 보기는 비디오가 갈 곳(사이드바 또는 떠 있는 플레이어)을 보여 주고, 두 번 클릭해도 지금 있는 탭에 머무르며, 화면 가장자리에서 나오는 사이드바의 행에도 있습니다. ([#711](https://github.com/ZigaoWang/zigzag/issues/711))
- 스페이스 사이를 쓸어넘겨 분할 보기로 들어가거나 나올 때 각 페이지 위의 막대가 처음부터 끝까지 그대로 보이고, 막대를 꺼 두었다면 계속 없는 채로 보입니다. 손을 뗄 때 막대가 나타나면서 페이지가 아래로 튀지 않습니다. 페이지 사이의 틈도 손을 뗄 때 잠깐 메워지지 않고 그대로 유지됩니다. ([#649](https://github.com/ZigaoWang/zigzag/issues/649))
- 떠날 때의 모습으로 보여 줄 수 없는 탭(떠난 지 하루가 넘었거나, 그 뒤 크기가 바뀌었거나, 이미 다른 주소에 있거나, 백그라운드에서 열린 탭)으로 전환할 때도 더 이상 페이지가 그려질 때까지 기다리지 않습니다. 페이지의 색이 잠깐 나타나고, 준비되는 대로 페이지로 바뀝니다. 너비가 1280포인트를 넘는 페이지도 이제 떠날 때의 모습 그대로 나타납니다.
- 탭 개요에서 분할 보기의 카드가 각 페이지를 창에서와 같은 모습으로 보여 줍니다. 페이지 위에는 막대(뒤로, 앞으로, 다시 로드, 주소)가 있고 페이지 사이의 간격과 모서리도 같습니다. 이전에는 막대가 빠져 있었습니다. 설정 › 탭 › 분할된 페이지 위에 막대 표시가 꺼져 있으면 카드에도 막대가 없습니다. 파일의 카드에도 파일 위의 막대가 표시됩니다.
- 확장 프로그램이 탭의 소리를 듣는 동안 macOS의 오디오 서비스가 응답하지 않으면, 이제 확장 프로그램의 캡처가 몇 초 뒤에 끝나고 WebKit의 소리를 놓아 줍니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 동영상이 재생 중인 탭을 떠날 때(설정을 열거나 다른 스페이스로 쓸어 넘길 때 등) Zigzag가 가끔 종료되던 문제를 고쳤습니다.
- 텍스트를 소리 내어 읽는 확장 프로그램이 macOS 음성 서비스가 응답하지 않을 때 더 이상 Zigzag를 멈추게 하지 않습니다. 몇 초 후 확장 프로그램에 읽기가 실패했다고 알리고, 다음 읽기는 새 음성으로 진행됩니다. ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- SingleFile처럼 페이지를 파일로 저장하는 확장 프로그램이 Mac이 바쁠 때에도 다운로드가 끝난 것을 항상 알 수 있습니다.
- '매번 묻기'가 켜져 있을 때 다른 앱에서 연 다운로드 링크가 다시 파일을 저장할 위치를 묻습니다. 이전에는 Zigzag Mini가 저장 시트와 함께 닫혔습니다. 저장 시트가 열린 채로 윈도우를 닫으면 다운로드가 계속 기다리지 않고 취소됩니다. [sarekhamri](https://github.com/sarekhamri) 님께 감사드립니다. ([#726](https://github.com/ZigaoWang/zigzag/issues/726))
- 음성을 텍스트로 바꾸는 사이트가 녹음할 때처럼 마이크나 카메라만 사용하는 페이지에, 아무것도 재생하지 않는데 일시 정지와 음량이 있는 '지금 재생 중' 카드가 나타나지 않습니다.
- '테두리 없는 페이지'가 꺼져 있을 때 페이지 위 막대의 윈도우 버튼이 가장자리에 붙지 않고, 페이지의 왼쪽 가장자리와 위쪽 가장자리에서 같은 거리만큼 떨어져 표시됩니다. ([#727](https://github.com/ZigaoWang/zigzag/issues/727))
- '플로팅 사이드바 짧게 표시'가 켜져 있고 페이지 위에 주소 막대가 없을 때, 페이지 위로 나오는 사이드바에 윈도우 버튼이 표시되어 언제든 마우스로 윈도우를 닫을 수 있습니다. ([#728](https://github.com/ZigaoWang/zigzag/issues/728))
- 시작하기 카드가 모든 언어에서 지금 몇 단계인지와 모든 글을 보여 줍니다. 좁은 창에서도 마찬가지로, 한 줄에 다 들어가지 않으면 단계 표시, 제목, 설명이 카드 너비 전체에 필요한 만큼의 줄로 표시되고 그 아래에 키, 건너뛰기, ×가 놓입니다.
- 다른 스페이스로 스와이프하면 주소창의 확장 프로그램 버튼과 읽기 도구가 잠시 뒤에 튀어나오지 않고 도착할 때 이미 보이며, 스와이프가 멈출 때 사이드바가 살짝 밀리지 않습니다.
- 업데이트 후 알림이 시작하기 안내 위에 더 이상 겹쳐 뜨지 않습니다. 안내가 끝나거나 종료될 때까지 기다렸다가 한 번 표시됩니다.
- 시작하기가 ‘투어를 끝내겠습니까?’라고 물을 때 Mac 대화상자처럼 ‘투어 끝내기’가 먼저, 기본 버튼인 ‘계속하기’가 마지막에 놓여 빠르게 클릭하거나 Return 키를 눌러도 가이드가 계속됩니다. Esc 키도 계속하기로 동작합니다. 버튼은 카드 가장자리에서 위아래와 같은 거리에 놓이고, 좁은 창에서는 질문 글이 잘리지 않고 버튼 위에서 줄바꿈됩니다.
- '고정된 탭을 타일로 표시'가 켜져 있을 때 즐겨찾기가 모든 스페이스에서 같은 모양으로 보입니다. 이전에는 고정 타일이 많은 스페이스에서는 좁아지고 적은 스페이스에서는 넓어졌습니다. 이제 즐겨찾기와 고정 타일은 각자의 개수로 행을 채우며, 한 행의 최대 개수는 '행당 즐겨찾기 수'를 따릅니다. ([#730](https://github.com/ZigaoWang/zigzag/issues/730))
- '화면 가장자리에서 사이드바 표시'와 '플로팅 사이드바 짧게 표시'가 모두 켜져 있을 때, 다른 앱 위로 나오는 사이드바가 윈도우의 플로팅 사이드바처럼 화면 높이의 3분의 2가 되고 위아래로 6분의 1씩 비워집니다. 이전에는 화면 높이 전체를 차지했습니다. ([#732](https://github.com/ZigaoWang/zigzag/issues/732))
- 떠 있는 미니 플레이어 위쪽의 사이트 이름이 Zigzag의 다른 글자 버튼처럼 양 끝이 둥근 모양이 되었고, 이름도 끝에서 조금 더 떨어졌습니다.
- 설정 › 다운로드에서 규칙 순서에 관한 안내가 '나의 스페이스' 아래처럼 목록 아래 한 줄로 표시됩니다. 이전에는 목록 안에 별도의 행으로 있었습니다.
- Mac의 사운드 서비스가 멈춘 상태에서 아무 동작도 없는 단축키를 누르는 등 경고음이 날 때 Zigzag가 더 이상 멈추지 않습니다. 이제 경고음은 백그라운드에서 재생되고 윈도우는 계속 반응합니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 주소 막대가 페이지 위에 있을 때 사이드바에서 쓸어넘겨 다른 스페이스로 가면, 탭이 없는 스페이스처럼 그 페이지가 막대 아래로 들어와 뒤로, 앞으로, 주소와 확장 프로그램이 가려지지 않습니다. ([#731](https://github.com/ZigaoWang/zigzag/issues/731))
- 스페이스 사이를 스와이프하고 손을 뗄 때 도착하면서 깜박이지 않습니다. 빈 스페이스의 워드마크가 잠깐 밝아지지 않고, 사이드바 가장자리에 남은 그림자가 마지막에 사라지는 일도 없습니다. 투명 유리에서는 도착할 때 사이드바 유리가 잠깐 더 불투명해 보이지 않습니다. ([#736](https://github.com/ZigaoWang/zigzag/issues/736))
- ⇧⌘T로 다시 연 탭에서도 Vimium, Dark Reader 같은 확장 프로그램이 동작합니다. 이전에는 탭을 닫고 새로 열 때까지 동작하지 않았습니다. 고정된 그룹이나 고정된 분할 화면을 고정 해제해 돌아오는 탭도 마찬가지입니다. ([#738](https://github.com/ZigaoWang/zigzag/issues/738))
- 잠든 탭을 클릭하고 바로 ⌘T나 ⌘L을 누르면 페이지가 다시 로드되는 동안에도 입력한 내용이 필드에 들어갑니다. 이전에는 로드하면서 자체 입력란에 커서를 두는 페이지가 키보드를 가져갔습니다. ([#739](https://github.com/ZigaoWang/zigzag/issues/739))
- 메모리가 부족한 Mac에서 페이지가 사이트에 연결되는 동안 Zigzag가 1초 넘게 멈추지 않습니다. 신뢰하기로 한 인증서와 비교하려고 모든 사이트의 인증서를 읽었고, macOS의 인증서 서비스 때문에 기다려야 할 때가 있었습니다. 이제는 신뢰하기로 한 사이트의 인증서만 읽습니다. ([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- 다운로드 패널이 한 가지 너비를 유지하며, 다운로드가 늘 때마다 넓어지거나 높아지지 않습니다. 긴 파일 이름은 가운데가 줄어들고, 긴 상태 문구는 최대 세 줄로 줄바꿈되며, 들어갈 수 있는 것보다 다운로드가 많으면 목록이 패널 안에서 스크롤됩니다. ([#740](https://github.com/ZigaoWang/zigzag/issues/740))
- 파일을 다운로드하는 동안 Dock 아이콘의 진행 막대와 다운로드 패널이 각 파일의 아이콘을 1초에 여러 번 macOS에 묻지 않고 한 번만 만듭니다. 또 다크 페이지는 페이지에 필요한 스타일시트를 창을 멈추지 않고 가져옵니다. 바쁜 Mac이나 메모리가 부족한 Mac에서는 둘 다 Zigzag를 잠깐 기다리게 할 수 있었습니다. ([#716](https://github.com/ZigaoWang/zigzag/issues/716))
- 열린 즐겨찾기의 × 테두리가 Zigzag가 라이트나 다크로 바뀔 때 알맞은 색으로 바뀝니다. 이전에는 처음 포인터를 올렸을 때의 모양 그대로 남아 있었습니다.
- 사이트 제어에서 Shift 키를 누른 채 퍼센트를 클릭해 확대/축소 비율을 입력할 때, 입력란이 윈도우의 라이트나 다크를 따릅니다. 이전에는 다크 Mac에서 라이트 스페이스를 쓰거나 그 반대일 때 Mac의 모양을 따랐습니다.
- 60Hz보다 빠른 디스플레이에서, YouTube 동영상 페이지처럼 동영상을 재생하거나 애니메이션을 돌리느라 따라가지 못하는 페이지는 이제 몇 번 클릭하거나 키를 누르면 60fps 근처로 안정되어 재생, 일시정지, 타임라인이 다시 바로 반응합니다. 이전에는 Zigzag가 스크롤할 때만 페이지를 확인해서, 이런 페이지는 클릭에 1초 이상 늦게 반응했습니다. 따라가는 페이지는 계속 디스플레이의 최대 주사율로 그려지고, 도움말 › 문제 보고에는 사이트마다 붙잡아 둔 이유가 나옵니다. 60 근처로 붙잡은 페이지는 바쁠 때도 다음 페이지를 기다리지 않고 바로 새 주사율을 따릅니다. ([#687](https://github.com/ZigaoWang/zigzag/issues/687))
- 개발자 모드에서 페이지 크기 옆 크기 칸에 1e20처럼 크기로 쓰기에는 너무 큰 숫자를 입력해도 Zigzag가 더 이상 강제 종료되지 않습니다. 99999를 입력했을 때처럼 가장 큰 크기가 됩니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#743](https://github.com/ZigaoWang/zigzag/pull/743))
- 인용, 목록, 강조가 64단계보다 깊게 중첩된 Markdown 파일은 이제 탭에서 일반 텍스트로 열립니다. 이전에는 이런 큰 파일 때문에 Zigzag가 강제 종료되었습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#744](https://github.com/ZigaoWang/zigzag/pull/744))
- 쉼표 10만 개로 된 줄처럼 아주 넓은 행 하나가 있는 CSV 파일을 보여 줄 때 Zigzag가 더 이상 수 GB의 메모리를 쓰지 않습니다. 표에는 처음 1,000개 열이 표시되고 그렇다고 알려 주며, 원본에서 모두 볼 수 있습니다. [fatyzzz](https://github.com/fatyzzz) 님께 감사드립니다. ([#745](https://github.com/ZigaoWang/zigzag/pull/745))
- 독일어나 러시아어처럼 버튼 이름이 긴 시트에서도 각 버튼의 글자가 잘리지 않고 모두 보입니다. 시트가 넓어지거나, 버튼이 위아래로 쌓이며 주 버튼이 맨 위, 취소가 맨 아래에 놓입니다. 이전에는 버튼이 한 줄에 몰려 글자가 서로 겹쳤습니다.
- 사이트 자체는 웹 페이지를 보내는데 페이지가 일반 텍스트로 탭에 도착하는 경우(Mac이 잠자기에서 깨어난 뒤의 Microsoft Teams 등), 줄 번호·'줄 바꿈'·'원본'이 있는 텍스트 뷰어에 HTML을 보여주지 않고 페이지를 보여줍니다. 이전에는 새로고침하거나 다시 시작해도 탭에 그 텍스트가 남아 있었습니다. ([#748](https://github.com/ZigaoWang/zigzag/issues/748))
- '고정된 페이지 제거', '폴더 제거', '라이브 폴더 삭제', '탭 고정 해제' 후 ⌘Z를 누르면, 그 사이에 폴더를 열거나 닫았거나 라이브 폴더가 업데이트되었거나 다른 Mac에서 변경 사항이 들어왔더라도 제거한 항목이 원래 자리로 돌아옵니다. 이전에는 스페이스나 고정된 탭이 변경되어 실행 취소할 수 없다고 표시되고 고정된 페이지가 사라진 채로 남았습니다.
- 고정된 분할 화면에서 '고정된 페이지 제거'가 이제 '고정된 페이지 2개 제거'로 표시되고, 그 뒤의 알림도 2개를 제거했다고 알려 줍니다. 두 페이지가 모두 제거되기 때문입니다. 이전에는 둘 다 1개라고 표시했습니다.
- 스페이스 편집기가 열린 상태에서 키보드로 다른 스페이스로 전환하면 편집기가 닫히고 그 안에서 한 작업은 유지됩니다. 이전에는 떠난 스페이스의 편집기가 열린 채로 남아, Esc를 누르면 이미 떠난 새 스페이스가 제거될 수 있었습니다.
- 좁은 윈도우에서는 페이지에 최소 360포인트가 남도록 넓은 사이드바가 좁아지고, 윈도우가 다시 넓어지면 선택한 너비로 돌아옵니다. 이전에는 좁은 윈도우에서 넓은 사이드바가 페이지를 가는 띠처럼 남겨 둘 수 있었습니다.
- 새 스페이스에는 항상 다른 스페이스 이름에 없는 번호가 붙습니다. 이전에는 스페이스를 제거한 뒤 새로 만든 스페이스가 두 번째 '스페이스 3'처럼 이미 있는 이름을 받을 수 있었습니다.
- 팝업 윈도우도 탭처럼 카메라, 마이크, 위치, 화면 공유에서 사이트 제어를 따릅니다. 차단으로 설정한 사이트는 거부되고, 묻기로 설정한 사이트는 팝업을 연 윈도우에서 묻습니다. 이전에는 팝업의 페이지가 이 설정을 우회했습니다.
- Zigzag가 iCloud의 모든 항목을 다시 읽는 동안 항목 하나를 받지 못하더라도, iCloud와 동기화가 이 Mac에서 고정된 탭, 즐겨찾기, 스페이스를 제거하지 않습니다. 이전에는 그 읽기에서 빠진 항목을 다른 Mac에서 제거된 것으로 처리했습니다.
- 멈춘 암호 관리자처럼 브라우저 확장 프로그램이 보내는 내용을 더 이상 읽지 않는 앱 때문에 Zigzag가 멈추지 않습니다. Zigzag는 백그라운드에서 보내고, 대기 중인 양이 너무 많거나 앱이 1MB가 넘는 메시지 하나를 보내면 Chrome처럼 연결을 끝냅니다.
- Zigzag 종료 시 쿠키 지우기가 켜져 있을 때, 종료하면서 미처 지우지 못한 쿠키는 다음 실행 때 페이지가 로드되기 전에 지워집니다. 이전에는 그대로 남았습니다.
- 클릭이나 키 입력 한 번에 페이지가 묻지 않고 열 수 있는 팝업은 하나입니다. 이전에는 WebKit이 클릭과 연결하지 않은 경우, 페이지가 그 후 1초 동안 팝업을 몇 개든 열 수 있었습니다.
- 실행 시 스페이스와 고정된 탭이 담긴 파일을 읽을 수 없으면, Zigzag가 이를 알리고 파일을 보관하며 마지막 업데이트 이전 백업을 복원할 수 있는 설정 › 일반을 안내합니다. 이전에는 아무 말 없이 처음부터 시작했습니다.
- 사이트가 이름과 암호를 요청해도, 빈 팝업처럼 자체 사이트가 없는 페이지 위에는 로그인 시트가 더 이상 나타나지 않습니다. 암호화되지 않은 http에서는 Safari처럼 이름과 암호가 암호화되지 않은 상태로 전송된다고 시트에 표시됩니다.
- 작성 중인 이메일이나 댓글처럼 저장되지 않았을 수 있는 변경 사항이 있는 페이지는 링크, 새로고침, ⌘W, 윈도우 닫기, Zigzag 종료로 페이지를 떠나기 전에 '이 페이지를 떠나겠습니까?'라고 묻습니다. '머무르기'를 누르면 페이지가 그대로 남습니다. 이전에는 묻지 않고 떠났습니다. 묻지 않는 페이지는 여전히 바로 닫히고, 잠자는 탭은 묻지 않습니다.
- 비공개 Zigzag Mini에서 페이지를 확대/축소해도 더 이상 해당 사이트의 확대/축소로 저장되지 않습니다. 비공개 윈도우처럼 그 페이지가 열려 있는 동안만 유지됩니다.
- 사이트 제어를 키보드로 열 수 있습니다. 보기 › 사이트 제어… 또는 명령 막대의 사이트 제어…를 선택하면 앞에 있는 페이지의 사이트 제어가 열립니다.
- 설정에서 ⌘F를 누르면 키보드 위치와 상관없이 설정 찾기로 이동합니다. 이전에는 설정 아래의 빈 페이지 위에 찾기 막대가 열릴 수 있었습니다.
- 명령 막대의 설정…은 privacy나 shortcuts처럼 입력한 패널을 엽니다. 이전에는 항상 일반이 열렸습니다.
- 영어로 개수를 표시할 때 1개도 올바르게 표시됩니다. 예: 1 sites 대신 1 site.
- Mac에서 동작 줄이기가 켜져 있으면 설정 › 모양의 동작 줄이기가 켜짐으로 표시되고, 그 이유가 한 줄로 표시됩니다. 이전에는 동작이 줄어든 상태에서도 꺼짐으로 표시되었습니다.
- 책갈피 페이지의 ‘모두 탭으로 열기’는 사이드바의 고정 폴더에서처럼 ⌘Z로 한 번에 실행 취소할 수 있습니다.
- 다운로드용 폴더나 앱을 고르는 창이 해당 윈도우의 시트로 열려 다른 윈도우는 계속 사용할 수 있습니다. 이전에는 닫힐 때까지 모든 윈도우를 막았습니다.

## [0.10.5] - 2026-12-10

### 수정 사항
- nytimes.com/athletic의 The Athletic처럼 자체 아이콘이 있는 사이트의 일부는 그 아이콘을 따로 사용합니다. 열어도 사이트의 다른 즐겨찾기와 탭 아이콘이 더 이상 바뀌지 않아 The New York Times와 The Athletic이 각자의 아이콘을 유지합니다. ([#734](https://github.com/ZigaoWang/zigzag/issues/734))
- Zotero Connector가 페이지를 Zotero에 저장할 때처럼 페이지 안에서 동작하는 확장 프로그램의 버튼을 클릭해도 더 이상 그 확장 프로그램의 설정 페이지가 함께 열리지 않습니다. ([#735](https://github.com/ZigaoWang/zigzag/issues/735))
- 페이지에서 ⌘←와 ⌘→가 GitHub 등 여러 사이트에서 두 페이지씩 이동하던 문제를 고쳐, 다시 한 페이지씩 뒤로 또는 앞으로 갑니다. 이 키를 직접 쓰는 페이지에서는 Safari처럼 페이지가 키를 받습니다. [henrikbroselid](https://github.com/henrikbroselid) 님께 감사드립니다. ([#709](https://github.com/ZigaoWang/zigzag/issues/709))
- Safari 26 이전 버전이 있는 Mac에서 Slack에 로그인할 때 브라우저가 지원되지 않는다는 메시지가 더 이상 나오지 않습니다. Slack이 그 버전들을 거부하므로 이제 Slack 페이지에는 Zigzag가 Safari 26이라고 알립니다. [Br04lkv4m](https://github.com/Br04lkv4m) 님께 감사드립니다. ([#708](https://github.com/ZigaoWang/zigzag/issues/708))
- 확장 프로그램이 설정한 프록시는 이제 그 확장 프로그램을 끄거나 제거하는 즉시, 아직 시작되지 않았더라도 해제됩니다. 이전에는 Zigzag를 다시 시작할 때까지 페이지가 계속 그 프록시를 거쳤습니다. ([#647](https://github.com/ZigaoWang/zigzag/issues/647))
- 확장 프로그램이 탭의 소리를 듣는 동안 macOS의 오디오 서비스가 응답하지 않으면, 이제 확장 프로그램의 캡처가 몇 초 뒤에 끝나고 WebKit의 소리를 놓아 줍니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 텍스트를 소리 내어 읽는 확장 프로그램이 macOS 음성 서비스가 응답하지 않을 때 더 이상 Zigzag를 멈추게 하지 않습니다. 몇 초 후 확장 프로그램에 읽기가 실패했다고 알리고, 다음 읽기는 새 음성으로 진행됩니다. ([#664](https://github.com/ZigaoWang/zigzag/issues/664))
- 링크를 aria2 같은 서비스에 전달하는 다운로드 규칙이 Zigzag가 주소에서 추측했을 뿐인 파일 이름을 더 이상 보내지 않습니다. 그동안은 주소에 이름이 없는 파일이 UUID나 해시 이름으로 저장되었습니다. aria2의 out처럼 {filename}뿐인 매개변수는 이름이 추측일 때 빠지므로, 서비스는 사이트가 알려 주는 이름을 사용합니다. 사이트가 파일과 함께 보낸 이름은 그대로 전달되고, {referrer}처럼 값이 없는 토큰 하나뿐인 매개변수도 같은 방식으로 빠지며, 전달이 진행되는 동안 두 번 클릭한 다운로드는 한 번만 전달됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#714](https://github.com/ZigaoWang/zigzag/issues/714))
- 탭을 닫거나 탭이 잠자기 상태가 될 때 macOS의 스크린 타임이 페이지를 놓아주는 데 문제가 생기면 Zigzag가 가끔 종료되던 문제가 더 이상 발생하지 않습니다.
- Zigzag가 확장 프로그램의 API에 추가하는 상수(`chrome.scripting.ExecutionWorld` 등)가 확장 프로그램이 실행되는 동안 계속 남아 있습니다. 이전에는 일부 시작 시 Bitwarden의 백그라운드가 이를 찾지 못해 페이지에 스크립트를 추가하기 전에 멈췄습니다. ([#638](https://github.com/ZigaoWang/zigzag/issues/638))
- AI 앱의 탭 목록에 Zigzag에서 연 파일이나 설정, 방문 기록 같은 Zigzag 자체 페이지가 더 이상 나타나지 않습니다. 파일의 주소에 Mac의 사용자 이름과 폴더가 드러났습니다. AI 앱에는 웹사이트만 보입니다. ([#633](https://github.com/ZigaoWang/zigzag/issues/633))
- SingleFile 같은 확장 프로그램으로 저장한 페이지가 끝까지 다운로드됩니다. 이전에는 저장이 0KB에서 멈추고 확장 프로그램이 계속 기다릴 수 있었습니다. ([#623](https://github.com/ZigaoWang/zigzag/issues/623))

## [0.10.4] - 2026-12-06

### 수정 사항
- 다크 페이지가 켜져 있으면 다크 테마의 YouTube나 Twitch처럼 이미 어두운 사이트는 다시 어둡게 하지 않고 그대로 두므로, 패널과 동영상 위에 회색 상자가 더 이상 그려지지 않습니다. 원인을 찾아 주신 [miateo](https://github.com/miateo) 님께 감사드립니다. ([#712](https://github.com/ZigaoWang/zigzag/issues/712))
- 열린 윈도우가 없을 때 설치한 웹 앱, Zigzag Mini, AppleScript 또는 AI 앱에서 링크를 새로운 윈도우로 열어도 Zigzag가 다음번을 위해 보관하던 탭이 더 이상 바뀌지 않습니다. 열린 윈도우가 없으면 이제 ⌘N처럼 저장된 윈도우를 먼저 다시 엽니다.
- 스와이프하는 중에 클릭이나 단축키로 스페이스를 바꿔도 스페이스의 사진이 페이지 위에 남지 않습니다. ([#713](https://github.com/ZigaoWang/zigzag/issues/713))
- 고정된 탭이나 즐겨찾기가 있는 Split View에서도 ⌘Z가 일반 탭과 똑같이 작동합니다. 그 페이지를 닫거나 언로드해도 다른 페이지 옆으로 되돌아오고, ‘Split View로 열기’를 실행 취소하면 페이지가 열린 채로 남지 않습니다.

## [0.10.3] - 2026-12-03

### 수정 사항
- 다른 앱이 앞에 있을 때 Mission Control이나 App Exposé에서 Zigzag 윈도우를 클릭하면 바로 앞으로 나옵니다. 이전에는 잠깐 다른 앱의 윈도우가 위에 보였습니다. ([#654](https://github.com/ZigaoWang/zigzag/issues/654))
- 확장 프로그램이 탭의 소리를 듣는 동안 macOS의 오디오 서비스가 응답하지 않아도 Zigzag가 더 이상 멈추지 않습니다. 몇 초 후 확장 프로그램의 캡처가 이유를 알리며 끝나고, 탭은 계속 재생됩니다. macOS에서 Zigzag의 사운드 녹음을 허용하지 않은 경우 어디에서 켜는지 알려 줍니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#664](https://github.com/ZigaoWang/zigzag/issues/664))

## [0.10.2] - 2026-12-01

### 수정 사항
- 탭을 열거나 닫은 탭을 다시 열어도 Zigzag가 더 이상 멈추지 않습니다. 새 탭마다 WebKit의 백그라운드 구성을 따로 시작해 계속 붙잡고 있어서, 탭을 열 때마다 느려지고 시간이 지나면 Mac의 다른 앱까지 멈출 수 있었습니다. ([#653](https://github.com/ZigaoWang/zigzag/issues/653))

## [0.10.1] - 2026-11-29

0.10.0 수정 사항: 뒤로/앞으로 스와이프가 다시 매끄러워져 멈춤, 깜빡임, 빈 이름이 없으며, 방문 기록 메뉴에 각 페이지가 한 번만 표시됩니다.

### 수정 사항
- 페이지를 연 탭으로 돌아가는 스와이프를 시작할 때 Zigzag가 잠시 멈추지 않습니다. 페이지 사진은 찍을 때 백그라운드에서 그려지고, 아직 준비되지 않은 사진은 페이지의 색상, 아이콘, 이름으로 표시됩니다. ([#619](https://github.com/ZigaoWang/zigzag/issues/619))
- 뒤로 또는 앞으로 스와이프할 때 떠난 페이지가 잠깐 보이거나 이동할 페이지의 오래된 사진이 보이지 않습니다. 사진은 마지막으로 본 페이지 모습이며, 그 페이지가 떠났던 위치에 그려질 때까지 유지됩니다. ([#621](https://github.com/ZigaoWang/zigzag/issues/621))
- 스와이프할 때 나타나는 페이지 이름 패널이 이름이 길 때 비어 있지 않습니다. 대신 줄여서 표시됩니다.
- 한 번의 스와이프에서 뒤로 가는 지점을 넘었다가 다시 아래로 돌아온 뒤 또 넘어도, 매번 페이지 이름이 보이고 이전 페이지가 밝아집니다.
- 방문 기록 메뉴가 각 페이지를 하루에 한 번 제목과 아이콘으로 보여 주고, 리디렉션과 로그인 페이지는 빼서 하루가 제목 없는 같은 사이트로 가득 차지 않습니다. 날짜마다 끝에 방문 기록 보기가 있고, 메뉴는 방문 기록을 읽을 때까지 기다리지 않고 열립니다. ([#622](https://github.com/ZigaoWang/zigzag/issues/622))
- 밝은 스페이스와 어두운 스페이스 사이를 쓸어넘기는 동작이 하나의 매끄러운 움직임이 되었습니다. 각 스페이스의 탭이 처음부터 끝까지 자기 색을 유지하므로 손가락을 떼기 전에 어두운 스페이스에서 제목이 사라지지 않으며, 윈도우 색상도 손가락 움직임에 맞춰 다음 스페이스의 색으로 바뀝니다.
- 다른 스페이스로 쓸어넘기면 손가락을 뗄 때까지 빈 페이지가 보이는 대신 그 스페이스의 페이지가 탭과 함께 밀려 들어오고, 페이지가 그려지면 깜박임 없이 실제 페이지로 바뀝니다. 목록이 포인터 아래로 지나갈 때 탭이 강조되거나 미리보기가 열리지 않습니다.
- 투명도를 최대로 올린 투명 유리에서 데스크탑의 색이 흐리게 비쳐, 다른 윈도우의 글자가 사이드바 글자 아래로 읽히지 않으며, 스페이스의 색이 두 번이 아니라 한 번만 입혀집니다.
- 투명 유리는 배터리 사용 중에도 macOS의 반투명 사이드바처럼 투명하게 유지됩니다. 저전력 모드에서만 젖빛으로 보이며, 스페이스 편집기의 유리 아래에 그렇게 표시됩니다.

## [0.10.0] - 2026-11-29

‘iCloud와 동기화’로 스페이스, 고정된 탭, 즐겨찾기, 설정이 모든 Mac에서 똑같이 유지되고, 화면 가장자리에서 여는 사이드바에서 옆에 페이지를 미리 볼 수 있습니다. 또한 Zigzag가 11개 언어를 더 지원하고, 호환성 모드는 스위치 하나로 사이트를 방해할 수 있는 기능을 끄며, 다운로드 규칙으로 저장된 파일을 전달할 수 있습니다.

### 새로운 기능
- ‘설정 › 일반’의 ‘iCloud와 동기화’: 스페이스, 프로필, 고정된 탭, 폴더, 즐겨찾기, 라이브 폴더, 설정이 같은 iCloud에 로그인한 모든 Mac에서 똑같이 유지되며, 사용자 본인의 iCloud 비공개 데이터베이스에 보관됩니다. 열린 탭, 방문 기록, 웹 사이트 데이터, 확장 프로그램은 각 Mac에 남고, 암호는 계속 iCloud 키체인으로 동기화됩니다. 켜면 이 Mac의 라이브러리와 iCloud의 라이브러리가 합쳐집니다. 양쪽에 모두 있는 항목은 더 최근 편집이 적용되고, 묻지 않고 제거되는 항목은 없으며, 먼저 백업이 저장됩니다. 설정에는 ‘마지막 동기화: 5분 전’처럼 마지막으로 동기화한 시점이 표시됩니다. ([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- 화면 가장자리에서 여는 사이드바에서 페이지를 미리 볼 수 있습니다. 탭 위에 포인터를 올려 두면 지금 사용 중인 앱 위, 사이드바 옆에 그 페이지가 나타나고, 탭에서 탭으로 옮겨 가는 동안 계속 나와 있습니다. 포인터가 패널 위에 있는 동안 계속 나와 있고, 패널이 사라지거나 Esc를 누르면 다시 접힙니다. 잠자기 상태의 탭은 이름만 보여 주고 계속 잠자기 상태로 남으며, 그 행이나 카드를 클릭하면 Zigzag의 그 탭으로 이동합니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#365](https://github.com/ZigaoWang/zigzag/issues/365), [#534](https://github.com/ZigaoWang/zigzag/pull/534))
- 이제 Zigzag를 일본어, 한국어, 독일어, 프랑스어, 이탈리아어, 스페인어, 포르투갈어(브라질), 러시아어, 네덜란드어, 폴란드어, 튀르키예어로 사용할 수 있으며, 언어마다 macOS와 Safari에서 쓰는 Apple의 용어를 따릅니다. Mac의 언어를 따르거나 ‘설정 › 일반 › 언어’에서 고를 수 있습니다.
- 제대로 작동하지 않는 사이트를 위한 호환성 모드가 ‘사이트 제어’의 ‘이 사이트’ 첫 번째 행에 생겼습니다. 스위치 하나로 그 사이트의 확장 프로그램, 광고 차단, 쿠키 배너, 숨긴 요소를 끄고, 끄면 그것들에 대해 해 둔 선택이 모두 돌아옵니다. 켜져 있는 동안 ‘사이트 제어’가 강조 색으로 표시되고, ‘설정 › 개인정보 보호 › 사이트 권한’에도 나타납니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#497](https://github.com/ZigaoWang/zigzag/issues/497))
- 다운로드 규칙이 주소 대신 파일을 전달할 수 있습니다. ‘전달’을 ‘파일’로 설정하면 Zigzag가 먼저 페이지의 세션으로 파일을 다운로드한 다음, 저장된 파일을 앱, 스크립트 또는 서비스에 넘깁니다. 링크는 여전히 주소를 전달하며, 파일 전달의 템플릿에서는 저장된 파일에 {file} 또는 {file_url}을 쓸 수 있습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#529](https://github.com/ZigaoWang/zigzag/issues/529))
- 다운로드 규칙이 {file_raw}로 저장된 파일 자체를 서비스에 보낼 수 있어서, 이제 ‘rTorrent로 보내기’가 .torrent 파일을 넘기고 비공개 트래커에서도 작동합니다. 서비스의 사용자 이름과 암호는 주소가 아니라 키체인에 보관됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#550](https://github.com/ZigaoWang/zigzag/pull/550))
- 라이브 폴더의 메뉴 맨 위에 마지막으로 업데이트된 시간이 ‘5분 전 업데이트됨’처럼 표시되고, 가져오는 동안에는 ‘업데이트 중…’으로 표시되며, 메뉴가 열려 있는 동안에도 바뀝니다. 폴더가 새 페이지를 확인하는 동안 아이콘의 배지에 도는 고리가 표시됩니다. Mail이 메일함을 확인할 때와 같은 방식입니다.
- ‘새로운 라이브 폴더’와 ‘라이브 폴더 편집’ 시트는 소스를 먼저 묻고, 메뉴를 입력란에 맞춰 정렬하며, 그 아래에 폴더에 표시될 내용과 30분마다(저전력 모드에서는 1시간마다) 확인한다는 것을 알려 줍니다. 사이드바와 같은 폴더 아이콘이 표시되고, 클릭하면 아이콘을 바꿀 수 있습니다. 이름을 비워 두면 붙게 될 이름이 표시되고, GitHub에서 쓸 수 없는 사용자 이름에는 표시가 붙습니다.
- ‘설정 › 모양 › 링크 위에 포인터를 올리면 주소 표시’가 생겼습니다. 끄면 링크 위에 포인터를 올려도 페이지 모서리에 막대가 나타나지 않으며, 브라우저 윈도우, Zigzag Mini, 웹 앱, 탭 개요에서 모두 같습니다. [sarekhamri](https://github.com/sarekhamri) 님께 감사드립니다. ([#537](https://github.com/ZigaoWang/zigzag/issues/537))
- ‘설정 › 모양 › 플로팅 사이드바 짧게 표시’가 생겼습니다. 사이드바를 숨긴 상태에서 페이지 위로 나오는 사이드바가 윈도우 높이의 3분의 2가 되고, 위아래로 6분의 1씩 비워 두며, 윈도우 버튼은 그 옆의 막대에 그대로 있습니다. 윈도우에 붙은 사이드바는 그대로입니다. [sarekhamri](https://github.com/sarekhamri) 님께 감사드립니다. ([#538](https://github.com/ZigaoWang/zigzag/issues/538))
- ‘설정 › 모양 › 고정된 탭을 타일로 표시’가 생겼습니다. 폴더 밖에 있는 고정된 탭이 즐겨찾기 아래에 타일로 표시되며, 즐겨찾기와 같은 격자 안에서 가는 선을 사이에 두고 놓입니다. 열기, 로드 해제, 메뉴 표시, 드래그는 기존의 행과 똑같이 됩니다. 폴더와 그 안의 페이지는 그대로 행으로 남습니다. [sarekhamri](https://github.com/sarekhamri) 님께 감사드립니다. ([#539](https://github.com/ZigaoWang/zigzag/issues/539))
- 설정의 긴 목록이 ‘사이트 권한’처럼 상자로 접힙니다. ‘단축키’의 각 메뉴, 저장된 답변을 안에 담은 각 다운로드 규칙, 각 종류의 기능 플래그, 그리고 항목이 세 개를 넘을 때의 ‘개발자 모드인 사이트’, ‘신뢰하는 인증서’, ‘페이지 크기’가 해당합니다. ‘설정 찾기’는 일치하는 항목이 있는 상자를 전과 같이 엽니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#536](https://github.com/ZigaoWang/zigzag/issues/536))
- ‘사이트 권한’의 자체 검색과 ‘설정 찾기’가 이제 권한과 선택으로도 사이트를 찾습니다. 카메라, 알림 또는 차단을 입력하면 그 선택을 한 모든 사이트가 사이트 이름 아래에 하나씩 표시됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#532](https://github.com/ZigaoWang/zigzag/issues/532))
- 방문 기록 검색은 악센트와 대소문자를 구분하지 않고, 모든 단어를 순서와 상관없이 찾아 표시하며, 일치하는 항목이 묶음 안에 숨는 일도 없습니다. 하루의 시간대마다 제목이 하나씩 있고, 같은 사이트의 두 페이지는 두 행으로 남으며, 목록은 화살표 키, Delete, ⌘Return, ⌘F와 사이트 전체를 제거하는 오른쪽 클릭에 반응합니다.
- 터치 디스플레이나 Sidecar iPad에서는 손가락으로 연 메뉴의 행이 더 높아지고, 작은 버튼 바로 옆을 탭하면 그 버튼이 눌리며, 선택한 여러 탭 중 하나를 길게 누르면 모두 함께 옮겨지고, 사이드바의 가장자리를 손가락으로 잡기가 더 쉬워졌습니다.
- ‘설정 › 탭 › Vim 키’가 생겼습니다. 기본적으로 꺼져 있습니다. ⌃J 및 ⌃K는 사이드바에서 아래와 위로, ⌃H 및 ⌃L은 이전 및 다음 스페이스로 이동하며, ⌥⌘와 화살표 키도 그대로 쓸 수 있습니다. 명령 막대가 열려 있으면 ⌃J 및 ⌃K로 그 목록을 이동합니다. [Laughing0900](https://github.com/Laughing0900) 님께 감사드립니다. ([#567](https://github.com/ZigaoWang/zigzag/issues/567))

### 변경 사항
- 두 손가락으로 쓸어 넘겨 뒤로 가거나 앞으로 가는 동작이 더 부드러워졌습니다. 더 짧은 거리나 가벼운 쓸기에도 동작하고, 페이지가 위아래로 밀리지 않으며, 페이지가 어긋난 채로 남는 일도 없습니다. 탭, Split View, Zigzag Mini에서 모두 같습니다.
- ‘Zigzag에 관하여’의 ‘나의 Zigzag 카드’를 진짜 카드처럼 다시 그렸습니다. 이름이 더 커지고, ‘부터’ 앞에 월과 연도가 들어가며, Z가 모서리에 눌러 새겨지고, 젖빛 유리, 펄 포일, 아노다이징 그래파이트, 리넨 종이 마감을 견본 옆의 이름과 함께 고를 수 있습니다. ‘이미지로 저장’과 ‘공유’는 어울리는 배경 위에 카드를 올린 2400 × 1500 이미지를 만듭니다.
- ‘도움말 › 문제 보고’에 이제 서버가 10초 안에 응답하지 않거나 30초가 지나도 아무것도 표시되지 않는 페이지가 사이트와 단계별 소요 시간과 함께 기록되므로, 응답하지 않는 사이트와 느린 사이트를 구별할 수 있습니다. 개인 정보 보호 윈도우에서는 아무것도 기록하지 않습니다. ([#548](https://github.com/ZigaoWang/zigzag/issues/548))
- 쓸어서 뒤로 및 앞으로 이동하는 모습이 Mac의 다른 부분과 같아졌습니다. 페이지가 손가락을 따라 옆으로 밀려나며 이전 페이지의 이미지가 드러나고, 이 이미지는 드러날수록 밝아지며 페이지 가장자리에는 부드러운 그림자가 생깁니다. 앞으로 이동할 때는 다음 페이지가 현재 페이지 위로 밀려 들어옵니다. 여전히 같은 짧은 거리만 쓸면 되고, 손을 떼면 나머지가 바로 한 번에 넘어가고, 불러오는 동안에도 이전 페이지가 윈도우를 채우고 막대에는 그 이름이 표시되어 느린 페이지 때문에 쓸기가 중간에 멈춰 있는 일이 없습니다. 손을 떼면 뒤로 가는 지점에 이르면 트랙패드의 진동과 함께 이전 페이지가 밝아지며 제자리를 찾고 그 이름이 표시됩니다. Zigzag를 연 뒤 아직 보지 않은 페이지는 대신 그 페이지의 색상, 아이콘, 제목을 보여줍니다. 동작 줄이기를 켜면 제자리에서 페이드됩니다.
- ‘전체 화면 비디오 채우기’가 ‘전체 화면’일 때 포인터를 위쪽 끝으로 옮겨도 비디오 위로 막대가 내려오지 않습니다. Safari와 Chrome처럼요. Esc로 여전히 끝낼 수 있고, ⌘L과 ⌘T는 입력하는 동안 막대를 내리며, ⌘F는 여전히 페이지에서 찾습니다. ([#462](https://github.com/ZigaoWang/zigzag/issues/462))

### 수정 사항
- 페이지 위에 Zigzag Mini를 열었을 때 어두워진 페이지 위에서 스크롤해도 뒤에 있는 페이지가 더 이상 움직이지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#531](https://github.com/ZigaoWang/zigzag/pull/531))
- 웹 사이트가 이 Mac의 앱에 접근하도록 허용하기 전의 안내가 이제 단계를 순서대로 알려 줍니다. 먼저 설정을 켠 다음 각 사이트의 ‘사이트 제어’에서 그 사이트를 켜고, 설정을 끄면 모든 사이트가 중지됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#533](https://github.com/ZigaoWang/zigzag/issues/533))
- 설정에서 ‘웹 사이트가 저장한 데이터’나 ‘다운로드 및 링크 전달’처럼 제목 옆에 버튼이나 검색이 있는 목록이 더 이상 그 컨트롤 바로 아래에서 시작하지 않습니다. 다른 제목과 같은 간격을 그 아래에 둡니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#527](https://github.com/ZigaoWang/zigzag/issues/527))
- 설정이 더 빨리 열립니다. 각 섹션의 행은 처음 열 때 만들어지고, 접힌 상자의 행은 상자를 열거나 검색이 그 안을 살펴볼 때 만들어지므로, 일반에서 설정을 열어도 더 이상 다운로드, 단축키, 개발자를 만들지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#536](https://github.com/ZigaoWang/zigzag/issues/536))
- 목록에 더 이상 없는 여러 프로필의 데이터가 있을 때 설정을 프로필에서 열면 멈추던 문제가 없어졌습니다. 세 개를 넘으면 개수를 알려 주는 하나의 상자로 접힙니다.
- 번역한 페이지는 바뀌어도 번역된 상태로 유지됩니다. 스크롤하면 불러와지는 게시물과 댓글, 페이지가 업데이트하는 텍스트, Reddit처럼 다시 불러오지 않는 사이트의 다른 페이지가 오는 대로 번역되고, 긴 페이지도 중간에 멈추지 않고 끝까지 번역됩니다.
- ⌘W로 닫은 고정된 탭을 ⇧⌘T로 되살릴 수 있습니다. 탭은 원래 행에서 닫을 때의 페이지와 기록 그대로 다시 불러와집니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#549](https://github.com/ZigaoWang/zigzag/issues/549))
- Mac의 잠금을 해제하면 Zigzag 윈도우가 이전 모습 그대로 바로 나타납니다. 전체 화면에서는 화면이 잠깐 검게 남아 있지 않고, 윈도우 모드에서는 뒤에 있는 윈도우가 잠깐 비쳐 보이지 않습니다.
- 다른 Mac 앱처럼 길게 눌러 메뉴를 열고, 항목으로 밀어 손을 떼면 그 항목이 선택됩니다. 탭, 즐겨찾기, 폴더, 스페이스나 사이드바에서 오른쪽 버튼을 누르고 있거나 두 손가락 클릭을 유지하면 되고, 사이드바의 +, … 버튼, 드롭다운 같은 메뉴 버튼은 이제 누르는 순간 열립니다. 제목 막대에 있는 사이드바의 ‘뒤로’나 ‘앞으로’를 오른쪽 클릭하면 다시 목록이 열립니다.
- 고정된 페이지나 즐겨찾기에서 ⌘T를 누른 다음 ⌘W를 누르면, 일반 탭에서처럼 목록의 다른 탭이 아니라 그 페이지로 돌아갑니다.
- Chrome과 Safari처럼 웹 페이지가 윈도우에서 `browser`라는 이름을 더 이상 찾지 못하므로, 이를 확인하는 사이트가 Zigzag를 확장 프로그램의 페이지로 착각하지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#551](https://github.com/ZigaoWang/zigzag/issues/551))
- 닫은 뒤에 고정을 해제한 고정된 페이지를 ⇧⌘T로 되살리면, 탭 맨 위가 아니라 새 탭이 열리는 자리에 돌아옵니다.
- ‘AI 앱’ 윈도우를 표시한 뒤에도 화면 가장자리에서 여는 사이드바에 그 윈도우의 탭이 나오지 않습니다. 사이드바는 항상 사용자의 윈도우 중 하나의 것입니다.
- 사이드바 다운로드 버튼의 다운로드 진행 링이 어떤 스페이스 색상에서도 잘 보입니다. 링이 더 굵어지고 눈에 보이는 트랙 위에 놓이며, 사이드바와 뚜렷이 구별되는 색으로 표시됩니다. ([#564](https://github.com/ZigaoWang/zigzag/issues/564))
- 화면 가장자리에서 여는 사이드바 옆이나 Zigzag Mini에서 보고 있는 페이지가 더 이상 잠자기 상태가 되어 빈 페이지로 남지 않습니다. 그래도 잠자기 상태가 되면 이름 카드를 보여 줍니다.
- 화면 가장자리에서 여는 사이드바를 클릭하면 메뉴 막대의 키가 작동합니다. ⌘W는 강조된 탭을 닫고 ⌘R은 그 자리에서 다시 로드하며, ⌘L은 ⌘T처럼 윈도우를 앞으로 가져와 주소를 편집하게 합니다. 옆 페이지에서 누른 키는 그 페이지로 가므로 ⌘W를 누르면 페이지가 들어갑니다. 사이드바의 ‘다운로드’ 버튼은 패널 안에서 목록을 열고, +의 ‘새로운 폴더’, ‘새로운 라이브 폴더’, ‘새로운 스페이스’도 윈도우를 앞으로 가져오지 않고 패널에서 처리됩니다. 포인터가 행으로 가는 도중에 옆 페이지가 다시 접히지 않으며, 설정, 방문 기록, 보관함도 이제 다른 페이지처럼 그곳에 표시됩니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#558](https://github.com/ZigaoWang/zigzag/issues/558))
- 화면 가장자리에서 여는 사이드바 옆에 페이지를 꺼내 둔 채 스페이스를 전환하면 그 페이지가 바로 원래 탭으로 돌아가고, 사이드바는 새로운 스페이스에서도 나와 있습니다. 전환 직후 포인터를 멈춰도 떠나온 스페이스의 페이지가 다시 나오지 않습니다. ([#556](https://github.com/ZigaoWang/zigzag/issues/556))
- Feishu Docs의 Word, PDF, Markdown으로 다운로드처럼 숨겨진 프레임으로 파일을 넘기는 웹 앱에서 내보내면, 아무 일도 일어나지 않는 대신 다시 파일이 저장됩니다. 한 번 더 클릭한 뒤의 두 번째 내보내기도 처리되고, Zigzag가 보류한 다운로드는 항상 알려 줍니다. ‘사이트에서 파일을 다운로드하기 전에 묻기’가 켜져 있으면 페이지 자체의 다운로드처럼 먼저 묻습니다. ([#535](https://github.com/ZigaoWang/zigzag/issues/535))
- ‘iCloud와 동기화’를 통해 다른 Mac에서 바꾼 설정이 이제 재시동하지 않아도 바로 적용됩니다. 호환성 모드는 해당 사이트에서 확장 프로그램을 끄고 ‘사이트 제어’에 표시되며, 광고 차단, 다크 페이지, 사이드바와 주소 막대 위치, 페이지 확대/축소, 단축키, 윈도우 간 탭 공유, 사이트 아이콘, 개발자 도구도 함께 반영됩니다. ([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- Zigzag가 Time Machine에서 복원한 것 같은 이전 사본의 라이브러리를 열면, ‘iCloud와 동기화’가 이제 iCloud에서 최신 상태로 업데이트하기 전에 그 사본을 백업으로 저장합니다. 메시지도 라이브러리를 덮어쓴 것처럼 들리지 않게 이를 분명히 알리고 ‘Finder에서 보기’를 제공합니다. ([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- ‘iCloud와 동기화’가 켜져 있고 고정된 탭이 수천 개일 때, Zigzag가 동기화한 내용을 저장하는 동안 몇 초마다 잠깐 멈추지 않습니다. ([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- iCloud에 있는 라이브러리 사본이 재설정되었을 때, 변경 사항을 보내다가 재설정을 먼저 발견한 경우에도 ‘iCloud와 동기화’가 이제 이 Mac의 라이브러리를 다시 iCloud의 라이브러리와 합칩니다. 동기화를 끄고 다른 Mac에서 제거되었다고 알리지 않습니다. ([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- ‘iCloud와 동기화’에서 시계가 빠르게 설정된 Mac이 두 Mac에서 동시에 편집할 때마다 이기는 일이 없어졌습니다. iCloud의 시계를 기준으로 나중에 한 편집이 적용됩니다. ([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- ‘iCloud와 동기화’에서 수천 개 사이트의 스타일, 다크 페이지, 아이콘처럼 모두 합쳐 iCloud에 비해 너무 큰 설정이 있으면, 이제 ‘마지막 동기화’ 아래에 그렇게 알려 줍니다. 아무것도 올라가지 않았는데 ‘마지막 동기화’를 표시하지 않습니다. 고정된 탭과 스페이스는 계속 동기화되고, 다른 Mac의 설정도 그대로 받아옵니다. 고정된 탭이 iCloud에 비해 너무 큰 경우에도 ‘설정 › 일반’에서 알려 줍니다. ([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- ‘iCloud와 동기화’를 다시 켠 뒤 Zigzag가 아직 iCloud를 읽는 동안 고정한 페이지가 몇 분 동안 사이드바에서 사라지지 않습니다. ([#459](https://github.com/ZigaoWang/zigzag/issues/459))
- Hotspot Shield가 연결할 때처럼 자동 프록시 구성 스크립트를 설정하는 확장 프로그램은 이제 Zigzag가 거부했다는 것을 전달받습니다. 프록시가 설정된 줄 아는 사이 페이지는 프록시 없이 나가던 일이 없어졌습니다. ([#475](https://github.com/ZigaoWang/zigzag/issues/475))
- 빠르게 쓸어 뒤로 가거나 앞으로 갈 때도 다시 트랙패드에서 햅틱 피드백이 느껴집니다. 손을 떼면 뒤로 가거나 앞으로 갈 순간에 한 번 진동하고, 빠르게 튕기는 동작도 마찬가지입니다. 끝까지 가기 전에 손가락을 멈추고 손을 떼면 Safari처럼 제자리로 돌아갑니다. 터치 화면에서 손가락으로 쓸 때는 진동하지 않으며, 페이지가 쓸기 동작을 직접 처리할 수 있는 동안에도 진동하지 않습니다.
- 사이드바를 숨기고 페이지 위로 꺼내 둔 상태에서 사이드바의 메뉴를 열어도, 사이드바가 들어가 버려 메뉴만 페이지 위에 남는 일이 없습니다. 메뉴가 닫힐 때까지 나와 있다가, 포인터가 위에 없으면 다시 들어갑니다.
- 탭 개요의 검색에 입력하는 동안이나, 바쁜 Mac에서 설정을 표시하는 윈도우로 돌아올 때 Zigzag가 1초 이상 멈추지 않습니다.
- 뒤로 가기와 앞으로 가기 쓸기가 무거운 페이지에서도 손가락을 더 부드럽게 따라가고, 탭이 많이 열려 있을 때 Zigzag가 1분마다 잠깐 멈추지 않습니다.
- 웹 페이지에서 입력한 후 ⌘Z를 눌러도 Zigzag가 가끔 종료되지 않습니다.
- 스페이스의 고정된 탭이 접혀 있으면 로드된 페이지만 표시됩니다. ⌘W나 ×로 닫은 고정된 탭은 포인터가 사이드바를 벗어날 때까지 행이 남아 있어 포인터 아래에서 아무것도 움직이지 않고, 잠자기 상태이거나 Zigzag를 다시 연 뒤 로드되지 않은 탭은 더 이상 표시되지 않습니다. 닫힌 폴더 아래의 페이지도 같은 방식으로 동작합니다. ([#576](https://github.com/ZigaoWang/zigzag/issues/576))
- 페이지가 로드되지 않은 고정된 탭, 고정된 타일, 즐겨찾기는 흐리게 표시되는 대신 로드되지 않은 탭과 같은 점선 링이 아이콘 주위에 표시됩니다. 사이드바, 플로팅 사이드바, 화면 가장자리에서 여는 사이드바 모두 같습니다. ([#577](https://github.com/ZigaoWang/zigzag/issues/577))
- 스페이스 이름 옆의 프로필 이름은 스페이스가 둘 이상의 프로필에 나뉘어 있을 때만 표시되므로, 자체 프로필이 있는 스페이스를 삭제하면 사라집니다. 클릭하면 ‘설정 › 프로필’이 열립니다. 고정된 탭을 접는 화살표는 스페이스 이름과 같은 높이에 놓입니다. ([#578](https://github.com/ZigaoWang/zigzag/issues/578))
- 사이드바의 주소가 그 아래 행들과 같은 왼쪽 가장자리에서 시작합니다. ([#587](https://github.com/ZigaoWang/zigzag/issues/587))
- 뒤로/앞으로 쓸어넘기기가 더 이상 멈춘 채로 남지 않습니다. 쓸어넘기기를 시작할 때 페이지가 손가락을 그대로 따라옵니다. 손을 떼면 뒤로 가거나 앞으로 갈 순간에 손가락을 뗐는데 Mac이 이를 놓쳐도 다음에 트랙패드를 만질 때 이동이 이루어지며 화면에 남아 있지 않습니다. 뒤로 간 직후 스크롤해도 더 이상 이전 페이지가 잠깐 비치지 않습니다. ([#579](https://github.com/ZigaoWang/zigzag/issues/579))
- 미니 플레이어가 Chrome과 Arc처럼 실제로 보고 있는 비디오에서만 나타납니다. 소리를 켠 채 재생 중이고, 실제 플레이어만 한 크기로 화면에 보이며, 직접 재생했거나 한동안 재생된 비디오입니다. x.com 같은 피드에서 소리 없이 자동 재생되는 비디오, Taobao 같은 쇼핑몰의 작은 상품 비디오, 링크 미리보기는 탭을 전환하거나 Zigzag를 떠나도 더 이상 미니 플레이어를 띄우지 않습니다. ([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 터치 디스플레이에서 미니 플레이어를 탭하면 컨트롤이 나타나고, 한 번 더 탭하면 사라집니다. ([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 풀이 비디오 페이지처럼 같은 크기의 플레이어가 여러 개 있는 페이지에서 미니 플레이어가 검은 카드 대신 올바른 비디오를 보여줍니다. 보여줄 수 없는 비디오에는 사이트 이름과 계속 작동하는 컨트롤이 표시됩니다. 컨트롤은 더 옅게 어두워진 화면 위로 더 부드럽게 나타납니다. ([#582](https://github.com/ZigaoWang/zigzag/issues/582))
- 화면 가장자리에서 여는 사이드바 옆의 페이지가 포인터가 패널 어디에 있든, ‘다운로드’나 +, 스페이스 이름으로 가는 동안에도 계속 나와 있습니다. 스페이스를 전환해도 그 자리가 남아, 새 스페이스의 탭 위에 포인터를 올려 둘 때까지 그 스페이스의 빈 페이지를 보여 줍니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#556](https://github.com/ZigaoWang/zigzag/issues/556), [#572](https://github.com/ZigaoWang/zigzag/pull/572))
- README.md, .txt, 로그 같은 Mac의 텍스트 파일에서 중국어, 일본어, 화살표 등의 문자가 ‘ç®€ä½“’처럼 깨지지 않고 그대로 표시됩니다. Chrome처럼 UTF-8 파일은 UTF-8로 읽습니다.
- 터치 디스플레이에서 손을 댈 때 첫 번째 손가락이 위아래로 조금 움직여도, 페이지를 가로지르는 두 손가락 쓸기로 뒤로 또는 앞으로 이동하며 더 이상 페이지가 위아래로 스크롤되지 않습니다. 두 번째 손가락이 조금 늦게 닿아도, 전체 화면에서도, YouTube 같은 페이지에서도 매번 작동하며, 이런 페이지는 그 방향으로 스크롤할 수 있는 곳에서만 옆으로 쓸기를 가져갑니다. 위나 아래로 시작한 쓸어넘기기는 계속 스크롤됩니다. 도움말 › 문제 보고에 페이지에서의 최근 다섯 번의 터치 제스처가 어떻게 인식되었는지도 표시되며, 주소는 포함되지 않습니다. ([#581](https://github.com/ZigaoWang/zigzag/issues/581))
- 마우스를 연결했을 때처럼 Mac이 스크롤 막대를 항상 보여 줄 때, 어두운 페이지에는 Safari처럼 Mac 기본의 얇고 어두운 스크롤 막대가 표시되며, 오른쪽 가장자리에 넓은 밝은 회색 띠가 더 이상 나타나지 않습니다.
- 시작하기에서 클릭할 곳을 감싸는 링이 사이드바 가장자리에서도 그 모서리를 따릅니다.
- ⌘Z나 ⇧⌘T로 되살린 탭을 ⌘W로 닫으면 새 탭처럼 보고 있던 탭으로 돌아가고, 다른 탭으로 가지 않습니다. ([#601](https://github.com/ZigaoWang/zigzag/issues/601))
- 전체 화면에서 화면을 채운 비디오 위로 내려오는 막대가 이제 불투명해져, 페이지 자체의 제목이 비쳐 보이거나 버튼과 겹치지 않으며, 비디오의 전체 화면 버튼은 막대 아래로 내려갑니다. 전체 화면 페이지 위에 사이드바 버튼이 더 이상 남지 않습니다. 터치 디스플레이에서는 위쪽 모서리를 탭하면 잠시 나타나며, 윈도우에서도 마찬가지이고 그 배경은 이제 윈도우의 둥근 모서리를 따릅니다.
- 뒤로 또는 앞으로 스와이프하면 있던 페이지가 아니라 이동할 페이지의 그림 위로 페이지가 다시 밀려납니다. ([#611](https://github.com/ZigaoWang/zigzag/issues/611))

## [0.9.6] - 2026-11-27

0.9.5 수정 사항: WebKit의 네트워크 프로세스가 끝나도 유지되는 로그인, Bitwarden의 ‘생체 인식으로 잠금 해제’, 알람을 설정하는 확장 프로그램, 사이트 자체 막대 아래에 놓이는 전체 화면 동영상, ⌘T 직후의 ⌘W, 병음에서 영어로 전환, Mac의 그래픽 처리를 붙잡아 두던 비치는 윈도우.

### 수정 사항
- 중국어 병음에서 단어 중간에 영어로 바꿔도 페이지나 주소 막대에서 글자 사이에 공백이 남지 않습니다. Chrome과 같습니다.
- 유리가 ‘투명’인 비치는 스페이스에서 Zigzag가 아무것도 하지 않을 때, 빈 페이지나 설정에서도 더 이상 Mac의 그래픽 처리를 계속 붙잡아 두지 않습니다. macOS가 매 프레임마다 윈도우 전체와 그림자를 다시 그리고 있었는데, 이제 무언가 바뀔 때만 그립니다. 업데이트 카드의 진행 막대도 가려져 있는 동안에는 움직이지 않습니다.
- 주소 막대를 페이지 위에 두고 스페이스를 투명하게 했을 때, 재생 중인 동영상이 막대를 끈 때보다 Mac의 그래픽을 훨씬 많이 쓰지 않습니다. 이제 윈도우의 유리는 윈도우 전체가 아니라 사이드바 뒤에만 남습니다.
- 아무것도 하지 않는 윈도우가 더 이상 Mac의 그래픽 처리를 간헐적으로 붙잡아 두지 않습니다. 사이트의 새 아이콘처럼 스페이스를 그대로 두는 변경이나 배터리가 충전량을 알리는 일이 있으면, 윈도우 전체가 자기 색에서 같은 색으로 페이드되고 있었습니다.
- ⌘T로 막 연 탭을 닫으면 Safari와 Chrome처럼 아래 탭이 아니라 보고 있던 탭으로 돌아갑니다.
- 스페이스의 고정된 탭이 접혀 있을 때, 또는 닫힌 폴더 아래에 표시된 고정된 탭을 ⌘W로 닫아도 그 행이 사이드바에서 사라지지 않습니다. 스페이스를 전환하거나 고정된 탭이나 그 폴더를 다시 열거나 닫을 때까지 로드 해제된 채로 남습니다.
- Zoom의 웹 앱처럼 알림 표시를 요청하는 사이트가 요청할 때 스크립트 오류로 깨지지 않습니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#551](https://github.com/ZigaoWang/zigzag/issues/551))
- Mac의 메모리가 부족한 상태에서 몇 시간 동안 잠들어 있던 탭이 Azure DevOps나 Microsoft 365 같은 사이트에서 로그아웃된 채로 깨어나는 일이 없어졌습니다. 메모리가 부족할 때 macOS가 로그인 쿠키를 보관하는 WebKit 부분을 멈추게 하면, Zigzag가 페이지를 불러오기 전에 쿠키를 되돌려 놓습니다. Zigzag를 종료했다가 마지막 세션으로 다시 열어도 그 로그인이 유지됩니다. ([#502](https://github.com/ZigaoWang/zigzag/issues/502))
- Bitwarden의 ‘생체 인식으로 잠금 해제’가 이제 Bitwarden 앱에 연결됩니다. Zigzag가 Bitwarden에 앱과 이미 통신할 수 있다고 알려서 Bitwarden이 허용을 요청하지 않았고, 그다음에는 Zigzag가 앱 연결을 막고 있었습니다. 이제 Bitwarden이 요청하고 Zigzag가 허용할지 묻습니다. 전에 생체 인식을 켜 두었다면 Bitwarden 설정에서 ‘생체 인식으로 잠금 해제’를 껐다가 다시 켜세요. [retorquere](https://github.com/retorquere) 님께 감사드립니다. ([#484](https://github.com/ZigaoWang/zigzag/issues/484))
- 더 많은 권한을 요청하는 확장 프로그램 업데이트를 승인해도 나중에 허용해 둔 항목이 사라지지 않습니다. 예를 들어 Bitwarden이 ‘생체 인식으로 잠금 해제’를 위해 앱에 연결하는 권한입니다. [retorquere](https://github.com/retorquere) 님께 감사드립니다. ([#484](https://github.com/ZigaoWang/zigzag/issues/484))
- 프로필을 제거할 때 확장 프로그램이 아직 시작되는 중이어도 Zigzag가 종료되지 않습니다.
- 잠자기 상태의 탭이 있어도 로그인 페이지에서 iCloud 암호를 설정할 수 있습니다. 잠자기 상태 탭의 프레임을 요청해도 더 이상 실패하지 않으며, Chrome과 같습니다.
- 알람을 설정하는 The Marvellous Suspender 등의 확장 프로그램이 다시 작동합니다. 알람을 설정하면 이제 Promise가 반환되며, Chrome과 같습니다.
- 전체 화면 동영상이 Bilibili처럼 사이트 자체의 상단 막대나 옆 열에 가려지지 않습니다. ([#543](https://github.com/ZigaoWang/zigzag/issues/543))
- 윈도우 버튼이 표시되지 않는 곳에서 뒤로, 앞으로, 다시 로드 버튼 앞에 빈 공간이 남지 않습니다. 메뉴 막대가 내려오기 전의 전체 화면이 그런 경우입니다. [Lakeland97](https://github.com/Lakeland97) 님께 감사드립니다. ([#542](https://github.com/ZigaoWang/zigzag/issues/542))
- ‘행당 즐겨찾기 수’가 ‘자동’일 때 즐겨찾기가 행마다 고르게 나뉩니다. 네 개가 들어갈 자리에 여섯 개가 있으면 네 개와 두 개가 아니라 세 개씩 두 행이 됩니다.
- 선택한 즐겨찾기의 윗가장자리가 열 수가 바뀌어도 타일의 너비에 맞춰 유지됩니다.
