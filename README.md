# Pereval — iOS VPN-клиент на Xray-core (LibXray) + HevSocks5Tunnel

**Pereval** (читается «Перевал») — оригинальное имя клиента: горный перевал как метафора
безопасного прохода через ограниченную сеть. Иконка приложения — строго чёрно-белая
векторная эмблема: две снежные вершины с негативными снеговыми линиями и гребнями,
солнечный знак над перевалом, белый тоннель и уходящая к зрителю дорога (исходник:
`Design/icon.svg`, растр: `App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`).

SwiftUI-приложение (iOS 17+) с сетевым расширением `PacketTunnel`, которое поднимает
полноценный Xray-core внутри процесса расширения. Подписки принимаются **только** в виде
JSON-массива готовых конфигураций Xray (формат Happ / v2rayN «JSON Subscription»).
Ссылки `vless://` не парсятся, серверы не склеиваются в один общий JSON.

```
┌────────────────────────────── PacketTunnel.appex (NEPacketTunnelProvider) ─────────────────────────────┐
│                                                                                                         │
│  Приложения iOS                                                                                         │
│       │  IP-пакеты                                                                                      │
│       ▼                                                                                                 │
│  utun (packetFlow) ──fd──▶ HevSocks5Tunnel (lwIP tun2socks, C, heiher/hev-socks5-tunnel 2.21.0)        │
│                                   │                                                                     │
│                                   │ SOCKS5 TCP/UDP                                                     │
│                                   ▼                                                                     │
│                         127.0.0.1:10808 (единственный inbound, который оставляет XrayConfigAdapter)      │
│                                   │                                                                     │
│                                   ▼                                                                     │
│                         LibXray / Xray-core 26.12.22 (статический LibXray.xcframework)                 │
│                         outbounds + routing + balancers + observatory + dns + policy — как в подписке   │
│                                   │                                                                     │
│                                   ▼                                                                     │
│                         VLESS / VMess / Trojan / SS / WireGuard … (XHTTP, post-quantum, finalmask …)    │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

## 1. Структура проекта

```
pereval/
├── project.yml                         # XcodeGen-спека: App + PacketTunnel + App Group
├── .github/workflows/build-ipa.yml     # CI: сборка неподписанного Pereval-unsigned.ipa
├── App/
│   ├── PerevalApp.swift            # @main, @State AppModel
│   ├── AppModel.swift                  # @Observable @MainActor: состояние и действия
│   ├── TunnelManager.swift             # NETunnelProviderManager + async/await обёртка
│   ├── Info.plist
│   ├── App.entitlements                # App Group
│   ├── Assets.xcassets/
│   │   └── AppIcon.appiconset/         # иконка приложения (1024×1024, AppIcon)
│   ├── Components/
│   │   ├── Theme.swift                 # тёмная тема, карточки, SoftCapsuleButtonStyle
│   │   ├── Formatting.swift            # байты, скорость, таймер, трафик, срок действия
│   │   ├── ConnectButton.swift         # большая анимированная кнопка подключения
│   │   ├── ProfileBadgeView.swift      # бейдж serverDescription + LatencyBadge
│   │   ├── LocationRow.swift           # строка локации + меню URL/TCP ping
│   │   └── BannerView.swift            # toast-баннер и ErrorStrip
│   └── Views/
│       ├── RootView.swift              # TabView + глобальный баннер
│       ├── HomeView.swift              # главный экран
│       ├── LocationsView.swift         # подписки и локации
│       ├── ProfilePickerView.swift     # выбор локации (sheet с главного экрана)
│       ├── AddSubscriptionView.swift   # добавление URL подписки
│       └── DiagnosticsView.swift       # итоговый JSON + живые логи ядра
├── PacketTunnel/
│   ├── PacketTunnelProvider.swift      # NEPacketTunnelProvider: оркестрация Xray + Hev
│   ├── HevTunnel.swift                 # Swift-обёртка C-API HevSocks5Tunnel (@_silgen_name)
│   ├── Info.plist
│   └── PacketTunnel.entitlements       # App Group + packet-tunnel-provider
├── Shared/                             # компилируется и в App, и в PacketTunnel
│   ├── AppConfig.swift                 # ID, порт SOCKS5, TUN, ping, geo
│   ├── AppGroup.swift                  # контейнер App Group
│   ├── Models/
│   │   ├── Subscription.swift          # Subscription, SubscriptionUserInfo
│   │   ├── ProfileMeta.swift           # индекс локации, бейджи, группировка
│   │   ├── AppState.swift              # активная подписка/профиль
│   │   ├── TunnelStats.swift           # статистика extension ↔ app
│   │   └── PingOutcome.swift           # результат URL/TCP ping
│   ├── Services/
│   │   ├── SubscriptionService.swift   # загрузка, заголовки, атомарный импорт
│   │   ├── SubscriptionStore.swift     # файловое хранилище App Group
│   │   └── LatencyService.swift        # pingBatch (URL) и NWConnection (TCP)
│   └── Xray/
│       ├── JSONArrayScanner.swift      # потоковый разбор JSON-массива на элементы
│       ├── JSONFormatting.swift        # pretty-print для диагностики
│       ├── XrayConfigAdapter.swift     # адаптация одного профиля под туннель
│       ├── RuntimeConfigBuilder.swift  # сборка и запись runtime/xray-config.json
│       ├── ProfileEndpointExtractor.swift # адрес/тег outbound’а для ping и UI
│       ├── LibXrayBridge.swift         # CGoInvoke/CGoFree, методы LibXray API v3
│       ├── GeoAssets.swift             # копирование lite geo из бандла в App Group
│       └── CoreLog.swift               # core.log + last-error.txt
├── Resources/Geo/
│   ├── geoip.dat                       # lite: PRIVATE, RU (~350 КБ)
│   └── geosite.dat                     # lite: CATEGORY-RU, PRIVATE, RU-алиас (~55 КБ)
├── Scripts/
│   ├── build_geo.sh                    # пересборка lite geo
│   ├── fetch_libxray.sh                # скачивание LibXray.xcframework
│   └── build_hev.sh                    # сборка HevSocks5Tunnel.xcframework из исходников
├── tools/geolite/                      # Go-генератор lite geo (без вырезания логики Xray)
├── Design/icon.svg                     # исходник иконки (вектор)
└── Frameworks/                         # сюда CI кладёт LibXray/HevSocks5Tunnel.xcframework
```

## 2. Быстрый старт

### Через GitHub Actions (ничего кроме GitHub не нужно)

1. Запушьте каталог `pereval` в репозиторий (ветка `main`).
2. Workflow **Build unsigned IPA** (`.github/workflows/build-ipa.yml`) сам:
   - установит XcodeGen и Go;
   - соберёт lite `geoip.dat`/`geosite.dat` (`Scripts/build_geo.sh`);
   - скачает `LibXray.xcframework` версии `v26.12.22` (`Scripts/fetch_libxray.sh`);
   - соберёт `HevSocks5Tunnel.xcframework` из тега `2.21.0` (`Scripts/build_hev.sh`);
   - сгенерирует `Pereval.xcodeproj`, выполнит `xcodebuild archive` с `CODE_SIGNING_ALLOWED=NO`;
   - упакует `Payload/Pereval.app` (с `PlugIns/PacketTunnel.appex` и lite geo внутри) в
     `Pereval-unsigned.ipa` и положит его в Artifacts;
   - создаст GitHub Release с тегом `v1.0.0` и прикрепит к нему `Pereval-unsigned.ipa`
     (при повторном запуске ассет релиза обновляется). Для тега вида `v1.2.3` релиз
     создаётся с этим тегом; ручной запуск `workflow_dispatch` принимает тег параметром.
3. Сборка идёт на `macos-15-intel` (пул Intel меньше подвержен перебоям выдачи
   macOS-раннеров GitHub). Если job всё же отменяется до назначения машины
   (0 шагов, `runner_id: 0`), workflow **Retry runner-acquisition failures**
   (`.github/workflows/retry-cancelled.yml`) автоматически перезапускает его
   (до 5 повторов); реальные ошибки сборки не перезапускаются.

Репозиторий проекта: <https://github.com/ffefl1n/pereval>. Скачанный IPA **не подписан**.
Его нужно переподписать своим сертификатом и профилями (см. раздел 9) либо собрать в
Xcode с командой разработки.

### Локально на macOS

```bash
brew install xcodegen
bash Scripts/build_geo.sh                     # пересобрать lite geo (нужна сеть)
bash Scripts/fetch_libxray.sh v26.12.22
bash Scripts/build_hev.sh 2.21.0
xcodegen generate --spec project.yml
open Pereval.xcodeproj
```

В Xcode выберите свою команду (`Signing & Capabilities`) для обоих таргетов или собирайте
без подписи:

```bash
xcodebuild -project Pereval.xcodeproj -scheme Pereval -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -archivePath /tmp/Pereval.xcarchive archive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM=""
```

## 3. Подписки

- Загрузка: `GET` с `User-Agent: Happ/1.0`, `Accept: application/json, text/plain, */*`.
- Заголовки:
  - `profile-title` (поддерживается `base64:<payload>` и percent-encoding);
  - `subscription-userinfo: upload=…; download=…; total=…; expire=…` — используется на главном
    экране и в карточках подписок;
  - `profile-update-interval`, `support-url`, `profile-web-page-url`, `content-disposition`
    (запасной источник названия).
- Тело — JSON-массив `[XrayProfile]`. `JSONArrayScanner` находит границы каждого элемента,
  не поднимая весь массив в память. Для элемента читаются только `remarks`, `meta.serverDescription`
  и краткая сводка по `outbounds`; сам элемент байт-в-байт пишется в отдельный файл.
- Пустые/невалидные элементы и элементы без непустого `outbounds` пропускаются, их число
  сохраняется в `skippedCount`.
- ID профиля — первые 16 hex SHA-256 содержимого (при коллизии добавляется суффикс).
  Сырой JSON не переписывается.
- Обновление подписки собирает новую папку в `profiles/<id>.staging-…`, затем атомарно
  подменяет `profiles/<id>`; при ошибке старые локации остаются нетронутыми.

Бейдж локации строится из `meta.serverDescription`: `Auto`/«Авто» → **Автовыбор**,
`БС`/«белый список»/`WL`/`bypass` → **Обход**, «Резерв»/`backup` → **Резерв**, всё
остальное → **Локации**. Группировка в списке: Автовыбор → Обход → Резерв → Локации.

## 4. Адаптация конфигурации (`XrayConfigAdapter`)

На вход берётся **один** выбранный сырой JSON. Секции `outbounds`, `routing`, `balancers`,
`observatory`, `dns`, `policy` и все остальные неизвестные адаптеру поля не изменяются —
поэтому каскадные балансировщики (`main`, `backup`, `wl`, `leastLoad`, `leastPing`,
`roundRobin`), `loopback`-цепочки, `observatory`, XHTTP (`stream-one`, `stream-up`, `xmux`,
`downloadSettings`, ALPN `h3`), постквантовый VLESS (`mlkem768x25519plus`) и `finalmask`
(`header-custom`) доходят до Xray-core как есть.

Меняется только окружение iOS-туннеля:

| Поле | Что делает адаптер |
|---|---|
| `remarks`, `meta` | удаляются (не входят в схему Xray) |
| `log` | `{"loglevel":"warning","access":"none","dnsLog":false}` |
| `inbounds` | заменяется на один SOCKS5 inbound `socks-in`: `127.0.0.1:10808`, `udp: true`, sniffing `http/tls/quic` |
| `env` | добавляет `xray.location.asset=<AppGroup>/assets` и `libxray.conntrack=true`; остальные ключи сохраняются как строки |

Адаптер также формирует предупреждения для экрана диагностики:

- правила `routing` ссылались на теги исходных `inboundTag`, которые заменены на `socks-in`;
- в конфигурации есть geo-категории, которых нет в lite-файлах;
- в `outbounds` нет ни одного JSON-объекта.

Xray-core v26 сам применяет корневой `env` через `os.Setenv` при сборке конфигурации,
поэтому `xray.location.asset` и `libxray.conntrack` попадают в процесс до загрузки geo и
старта ядра. Дополнительно расширение вызывает `setenv("xray.location.asset", …)`.

## 5. LibXray

- Версия: `v26.12.22`, ассет `libxray-apple-cgo.zip` → `LibXray.xcframework` (статический
  `libXray.a`, модуль `LibXray`, заголовок `libXray.h`, минимальная iOS 15.0).
- Единственный C-вход: `char *CGoInvoke(char *requestJSON)`, освобождение — `CGoFree`.
- Формат запроса: `{"apiVersion":3,"method":"…","payload":{…}}`,
  ответ: `{"success":bool,"data":…,"error":"…"}`.
- Используемые методы:
  - `runXray` (`payload.xrayJson`) — запуск ядра в расширении;
  - `stopXray`, `getXrayState`, `xrayVersion`, `resetConnections`;
  - `pingBatch` — только в процессе приложения: не более 5 конфигураций за вызов,
    `payload: {configs:[{xrayJson, outboundTag}], timeout, url, warm:false}`, ответ
    `data.results[] = {success, delay, error}`.

> **Важно.** `pingBatch`/`testXray` нельзя вызывать в процессе расширения после `runXray`:
> LibXray держит жизненный цикл ядра и требует изолированный процесс. Поэтому URL ping
> выполняется в приложении, а расширение только запускает `runXray`. В `pingBatch` уходит
> исходный JSON профиля и тег первого proxy-outbound’а; LibXray сам берёт из него только
> `outbounds` и подтягивает зависимости `dialerProxy`. Конфигурации с `loopback`/`blackhole`/
> `freedom`/`dns` как целью ping не выбираются.

`libxray.conntrack=true` выставляется в `env` при первом (и единственном) `runXray` в процессе
расширения. Это позволяет `resetConnections` при `wake()` переоткрывать исходящие TCP-соединения
после смены сети.

## 6. Lite geo (экономия памяти в extension)

Ограничение памяти PacketTunnel-расширения — около 50 МБ, а полные `geoip.dat`/`geosite.dat`
весят десятки мегабайт. `tools/geolite` вырезает из protobuf-файлов v2fly только нужные
категории, не меняя формат:

- `geoip.dat`: `PRIVATE`, `RU` (~350 КБ);
- `geosite.dat`: `CATEGORY-RU`, `PRIVATE` + алиас `RU` (копия `CATEGORY-RU`, ~55 КБ).

Алиас `RU` нужен потому, что в `dlc.dat` v2fly больше нет категории `ru`, а конфигурации
часто ссылаются на `geosite:ru`. Итоговый набор ссылок, которые работают:
`geoip:ru`, `geoip:private`, `geosite:ru`, `geosite:category-ru`, `geosite:private`.
Любые другие `geoip:`/`geosite:` (например, `geosite:category-ads-all`) в lite-сборке
отсутствуют — адаптер покажет предупреждение, а Xray-core проигнорирует такое правило.
Если нужны дополнительные категории, добавьте их в `tools/geolite/main.go` и
`AppConfig.liteGeoReferences`, затем пересоберите `Resources/Geo` скриптом
`Scripts/build_geo.sh`.

Lite-файлы лежат в `Resources/Geo` и вшиваются в бандл `PacketTunnel.appex`. При старте
расширение копирует их в `<AppGroup>/assets/` (с проверкой размера), а путь передаётся
Xray через `xray.location.asset`.

## 7. HevSocks5Tunnel и TUN

- `HevSocks5Tunnel` (`heiher/hev-socks5-tunnel` `2.21.0`) собирается из исходников
  скриптом `Scripts/build_hev.sh` (iOS 15+, iOS Simulator, macOS, tvOS).
- Swift-обёртка `HevTunnel` объявляет три C-функции через `@_silgen_name`:
  `hev_socks5_tunnel_main_from_str`, `hev_socks5_tunnel_quit`, `hev_socks5_tunnel_stats`.
- YAML, передаваемый в hev:

  ```yaml
  tunnel:
    mtu: 8500
    ipv4: 172.19.0.1
    ipv6: 'fd00:1::1'
    icmp: 'off'
  socks5:
    port: 10808
    address: 127.0.0.1
    udp: 'udp'
    pipeline: true
  misc:
    log-level: warn
  ```

- `NEPacketTunnelNetworkSettings`: remote address `192.0.2.1`, IPv4 `172.19.0.1/255.255.255.252`
  с маршрутом по умолчанию, IPv6 `fd00:1::1/126` с маршрутом по умолчанию, DNS `1.1.1.1`,
  `8.8.8.8`, MTU 8500.
- **Получение файлового дескриптора TUN.** Публичного API для utun-fd у
  `NEPacketTunnelProvider` нет. Расширение сначала пробует KVC
  `packetFlow.value(forKeyPath: "socket.fileDescriptor")`, а если на iOS 16+ он вернул
  `nil` — сканирует открытые дескрипторы 0…1024 и ищет kernel-control сокет
  `com.apple.net.utun_control` (`getpeername` + `sockaddr_ctl`, подход WireGuard).
  Это недокументированные приёмы: они работают в актуальных версиях iOS, но не
  гарантируют прохождение App Store Review. Для sideload/TestFlight/корпоративной
  раздачи это стандартная практика tun2socks-клиентов.
- `HevTunnel.start(tunFD:)` не блокирует вызывающий поток: блокирующий C-вызов уходит на
  отдельную последовательную очередь. `stop()` выставляет флаг, вызывает
  `hev_socks5_tunnel_quit()` и ждёт завершения C-вызова (до 3 с), чтобы повторный старт в
  том же процессе не пересекался с глобальными переменными hev.
- Если hev завершился сам (например, не удалось инициализировать TUN), расширение пишет
  ошибку в `runtime/last-error.txt` и вызывает `cancelTunnelWithError`.

## 8. Хранилище App Group и обмен данными

Контейнер `group.com.ffeflin.pereval`:

```
subscriptions.json                      # [Subscription] — метаданные подписок
state.json                              # {activeSubscriptionID, activeProfileID}
profiles/<subscriptionID>/
    index.json                          # [ProfileMeta] — лёгкий индекс для UI
    <profileID>.json                    # сырой JSON одного профиля Xray (как в подписке)
runtime/
    xray-config.json                    # последний runtime-конфиг, ушедший в runXray
    core.log                            # stderr расширения: Xray-core + Hev + заголовки
    last-error.txt                      # последняя ошибка старта туннеля
assets/
    geoip.dat, geosite.dat              # lite geo, скопированные из бандла расширения
```

- Расширение при старте перенаправляет `stdout`/`stderr` в `runtime/core.log` через
  `open(O_WRONLY|O_CREAT|O_TRUNC|O_APPEND)` + `dup2`. Режим `loglevel=warning` и
  `access=none` означает, что в лог попадают только предупреждения/ошибки Xray, сообщения
  Hev и служебные заголовки. Заголовок сессии также перечисляет теги балансировщиков
  (`main`, `backup`, `wl`), чтобы фильтры на экране диагностики были информативны даже при
  отсутствии warning-сообщений.
- Протокол app ↔ extension: `handleAppMessage` понимает строки `"stats"` (возвращает
  JSON `TunnelStats` с ISO-8601 датами: `uploadBytes`, `downloadBytes`, `xrayRunning`,
  `profileID`, `startedAt`, `sampledAt`) и `"reset"` (вызывает `resetConnections`).
  `tx` hev = трафик из TUN (отдача/upload), `rx` = трафик в TUN (загрузка/download).
- Приложение опрашивает статистику и лог каждые 500 мс; таймер тикает с той же частотой.
- Ошибка `completionHandler(error)` не приходит в приложение от системы, поэтому расширение
  дублирует текст в `runtime/last-error.txt`, а приложение читает его по тику и при смене
  статуса VPN.

## 9. Подпись, App Group и переподпись unsigned IPA

Идентификаторы проекта:

| Что | Где задано | Значение |
|---|---|---|
| Bundle ID приложения | `project.yml`, `AppConfig.appBundleIdentifier` | `com.ffeflin.pereval` |
| Bundle ID расширения | `project.yml`, `AppConfig.tunnelBundleIdentifier` | `com.ffeflin.pereval.PacketTunnel` |
| App Group | `project.yml` (entitlements), `AppConfig.appGroupIdentifier`, `*.entitlements` | `group.com.ffeflin.pereval` |

Bundle ID расширения **обязан** начинаться с Bundle ID приложения и через точку.
App Group должен быть зарегистрирован в Apple Developer Portal и включён в оба
App ID. Расширению нужен capability **Network Extensions** (`packet-tunnel-provider`).
Как правило, для этого требуется платный Apple Developer Program; бесплатный
personal team может не выдать entitlement `packet-tunnel-provider`.

### Вариант А — собрать в Xcode (рекомендуется)

1. Замените `com.ffeflin.pereval` и `group.com.ffeflin.pereval` в `project.yml`,
   `AppConfig.swift`, `App/App.entitlements`, `PacketTunnel/PacketTunnel.entitlements`.
2. `xcodegen generate --spec project.yml`, откройте проект.
3. Для таргетов `App` и `PacketTunnel` выберите свою Team и убедитесь, что в Signing &
   Capabilities присутствуют App Groups (у обоих) и Network Extensions → Packet Tunnel
   (у расширения).
4. Подключите устройство и запустите. Первый запуск создаст VPN-конфигурацию в
   «Настройки → VPN и управление устройством → VPN».

### Вариант Б — переподписать `Pereval-unsigned.ipa`

Нужны: сертификат подписи (`.p12` + пароль), provisioning profile для App ID приложения
и отдельный profile для App ID расширения (в обоих включён App Group; в profile расширения —
`packet-tunnel-provider`). Порядок:

1. Распакуйте IPA, замените Bundle ID в `Payload/Pereval.app/Info.plist` и
   `Payload/Pereval.app/PlugIns/PacketTunnel.appex/Info.plist` (и при необходимости
   поправьте `NSExtensionPrincipalClass`, если меняли имя модуля).
2. Положите `embedded.mobileprovision` приложения в `Pereval.app/`, а профиль
   расширения — в `PlugIns/PacketTunnel.appex/`.
3. Сформируйте entitlements для каждого бинарника из ваших profile (App Group + для
   расширения `packet-tunnel-provider`).
4. Подпишите **сначала расширение**, затем приложение (вторым шагом — с `--entitlements`):

   ```bash
   codesign -f -s "Apple Development: Ваше Имя (TEAMID)" \
     --entitlements PacketTunnel.entitlements \
     Payload/Pereval.app/PlugIns/PacketTunnel.appex

   codesign -f -s "Apple Development: Ваше Имя (TEAMID)" \
     --entitlements App.entitlements \
     Payload/Pereval.app
   ```

5. Упакуйте `Payload` обратно в zip и установите через Xcode Devices / AltStore / Sideloadly
   и т.п. Проще всего использовать Xcode с автоматической подписью (вариант А).

Без переподписи IPA не установится на устройство: в нём нет подписи и
`embedded.mobileprovision`, а App Group без валидного entitlement недоступен (приложение
покажет баннер «Контейнер App Group недоступен…»).

## 10. Возможности и ограничения

- **Есть:** тёмный UI, главный экран с анимированной кнопкой и таймером сессии, карточка
  локации, выбор локации, скорости ↓/↑ из hev, остаток трафика/срок из
  `subscription-userinfo`, добавление/обновление/удаление подписок, группировка локаций,
  URL ping через Xray (`pingBatch`) и TCP ping, экран диагностики с итоговым JSON,
  предупреждениями адаптера и живым логом с фильтрами `main`/`backup`/`wl`.
- **Ограничения:**
  - lite geo содержит только `ru`/`category-ru`/`private`; остальные geo-категории
    игнорируются Xray (с предупреждением в диагностике);
  - уровень логов ядра — `warning` (access-лог выключен), поэтому info/debug-сообщения
    Xray, включая подробности выбора балансировщика, в `core.log` не попадают — видны
    только предупреждения/ошибки, заголовки расширения и теги балансировщиков;
  - `pingBatch` тестирует конкретный outbound, а не весь балансировщик (LibXray при
    `pingBatch` читает из конфигурации только `outbounds`);
  - TCP ping идёт напрямую с устройства и не учитывает прокси/DPI;
  - KVC-доступ к `socket.fileDescriptor` — недокументированный приём (см. раздел 7);
  - нет On-Demand, kill switch и автоматического переключения при смене сети (кроме
    `resetConnections` по `wake()`);
  - неподписанный IPA из CI предназначен только для последующей переподписи;
  - приложение не собирается локально на Linux: Swift/Xcode здесь недоступны, проверка
    Swift-кода выполнялась статически, а `tools/geolite` — через `go vet`/`go run`.
