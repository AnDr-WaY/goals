# «Цели» (Goals) — список дел и виджет на рабочий стол macOS

Минимальное личное приложение для macOS и настоящий системный виджет
WidgetKit: короткий список целей («что мне нужно сделать»), у каждой —
необязательный срок. Список виден на рабочем столе, правится в маленьком
окне редактора, а в виджете строки можно отмечать выполненными.

Почему так: WidgetKit не поддерживает ввод текста в виджетах — виджет
только отображает заранее подготовленные снимки (timeline entries).
Поэтому текст и даты вводятся в окне редактора, виджет лишь показывает
снимок и toggle-строки через AppIntent. Это системный виджет из галереи
macOS, а не картинка и не веб-обёртка.

## Возможности v1

- Виджеты 4 размеров (kind "GoalsWidget"): systemSmall, systemMedium,
  systemLarge, systemExtraLarge. Порядок задаёт ядро GoalsCore: сначала
  просроченные, затем по дате по возрастанию, затем без даты (новые выше);
  выполненные — отдельным приглушённым блоком. Шапка «Цели» + чип счётчика
  активных, при просрочке чип показывает их число; красный — только дата
  просрочки и чип. Состояния «Пока нет целей» и «Всё сделано» спокойные.
- Редактор 520×480 (минимум 420×320): текст + компактный DatePicker только
  по календарным дням, без времени. Если даты нет, вместо пикера — кнопка
  «Без даты» (ключ date.none): тап ставит сегодняшнюю дату, после чего
  появляется настоящий DatePicker; кнопка очистки даты (date.clear, ×)
  видна только когда дата задана; пустая строка без текста и даты при потере фокуса
  удаляется молча. Выполненные — в свёрнутой секции «Выполненные · N»,
  в редакторе перечёркнуты, в виджете — без зачёркивания. Автосейв
  не позже 300 мс + перезагрузка виджетов; закрытие окна не завершает app.

| Размер | Показывает | Toggle строки | Тап |
|---|---|---|---|
| systemSmall | до 3 активных | нет | весь виджет → goals://editor |
| systemMedium | до 3 активных | да | шапка/«Открыть» → редактор |
| systemLarge | до 6 активных + до 2 выполненных (всегда, когда есть выполненные — addendum §9) | да, и у выполненных | шапка → редактор |
| systemExtraLarge | 2 колонки: с датой до 8; без даты до 4 и выполненных до 3 | да | шапка → редактор |

Горячие клавиши редактора (UX-спецификация §4.4):

| Клавиша | Поведение |
|---|---|
| ⌘N | новая строка сверху активных, фокус в тексте |
| Enter | новая строка ниже текущей, фокус в ней |
| Esc | убрать пустую строку; непустую — вернуть фокус списку |
| Backspace в пустой строке | удалить строку (нет текста и даты) |
| Tab / ⇧Tab | текст → дата → следующая строка по кругу |

Нормы по размерам и редактору — docs/research/goals-ux-spec.md (§2, §4 и
addendum §9 от 2026-12-16: large показывает до 6 upcoming-строк и до 2
выполненных за hairline всегда при непустом `snapshot.completed`; дата
«Сегодня» — `primary` обычным начертанием `regular`, не `semibold`).

## Требования

- macOS 14.0+ (deployment target в project.yml и пакетах).
- Xcode 26+/27; проверено на этой машине: Xcode 27.3, macOS 27.2.1.
- XcodeGen: `brew install xcodegen` (проверено 2.49.0).

## Быстрый старт

```bash
scripts/build.sh     # xcodegen generate + сборка app и виджета
scripts/install.sh   # копия в ~/Applications/Goals.app, lsregister, ожидание pluginkit до 15 c
scripts/open.sh      # открыть установленное приложение и goals://editor
```

build.sh: env CONFIG=Release и DERIVED_DATA_PATH=... (по умолчанию Debug и
build/DerivedData), лог всегда в build/logs/. install.sh без sudo/killall.

Фактический релизный путь, которым интегратор поставил приложение 2026-12-16:

```bash
CONFIG=Release DERIVED_DATA_PATH=build/DerivedData-integrator scripts/build.sh
scripts/install.sh build/DerivedData-integrator/Build/Products/Release/Goals.app
scripts/open.sh   # ~/Applications/Goals.app + goals://editor
```

install.sh без аргумента ставит Debug из build/DerivedData — для поставки
всегда передавать путь релизной сборки явно.

### Добавить виджет на рабочий стол (только вручную, Q4)

API для программной установки виджета не существует:

1. Правый клик по рабочему столу → «Изменить виджеты». Второй путь: клик по
   дате/времени в меню-баре → «Изменить виджеты» внизу; для проверки виджет
   достаточно добавить в Notification Center — он и там должен отрисоваться.
2. Найти «Цели», выбрать размер, нажать «+» или перетащить на стол.
3. Сменить размер: правый клик по виджету. Убрать: правый клик → «Убрать виджет».
4. Small открывается целиком по тапу; в остальных размерах редактор открывает
   шапка «Цели». Кружок у строки только переключает выполненность.

## Проверка

```bash
scripts/verify.sh
swift test --package-path Packages/GoalsCore
swift test --package-path Packages/WidgetViews
scripts/logs.sh
```

verify.sh как реализован (шапка скрипта — источник правды): шаг 1 —
`swift test` пакетов GoalsCore и WidgetViews (scratch `.build-verify` внутри
каждого пакета); шаг 2 — `scripts/build.sh` с
`DERIVED_DATA_PATH=build/DerivedData-verify`, требуется Goals.app с вложенным
`GoalsWidget.appex`; шаг 3 — entitlements appex (FAIL при
`com.apple.security.app-sandbox`, печатается Identifier); шаг 4 — наличие
`Metadata.appintents` в appex; шаг 5 — регистрация в pluginkit (WARN, если
приложение ещё не установлено); шаг 6 — информационные логи за 10 минут
(процесс GoalsWidget, chronod с нашим bundle id, sandbox deny по goals.json;
никогда не FAIL). Скрипт ничего не ставит и не запускает; выход ненулевой
только при FAIL.

Снимки виджетов лежат в `build/snapshots/widget/` (40 PNG: 4 размера ×
5 состояний × светлая/тёмная тема; генерируются ImageRenderer-тестами
WidgetViews). Тесты не доказывают попадание виджета в галерею — это только
ручная установка на стол.

Примечание к логам: строка «Editor loaded N goals» пишется уровнем Info,
поэтому `log show` её не покажет без флага `--info` (или `--debug`).

## Данные

- Путь: ~/Library/Application Support/Goals/goals.json, рядом служебный
  goals.json.lock. Если появится entitlement App Group, код сам переключится
  на контейнер группы (StoreLocation) — в v1 entitlement нет, см. ниже.
- Формат: pretty JSON, отсортированные ключи, даты ISO-8601 (до секунды).
  Схема v1: {schemaVersion: 1, updatedAt, goals: [...]}; у цели поля id (UUID),
  text (обрезан), dueDate (дата или null, хранится началом дня), isDone,
  createdAt, updatedAt. Запись атомарна (temp + rename) под внутрипроцессным
  замком и межпроцессной блокировкой .lock. Битый/отсутствующий файл не
  роняет чтение: возвращается пустой список, причина помнится в ядре.
- Сброс: выйти из приложения и удалить goals.json (при желании и .lock).
  Бэкап — обычная копия файла.
- Запись через протокол: `GoalStoring` реализует `mutate` с дефолтной
  реализацией load → body → save; `GoalFileStore` переопределяет его под
  внутрипроцессным и межпроцессным замками на весь read-modify-write.
  Редактор (`EditorModel`) и `ToggleGoalDoneIntent` ходят только через
  `GoalStoring.mutate` — кастов к `GoalFileStore` в них нет.
- Посев 2026-12-16: файла goals.json не существовало, интегратор создал его
  через GoalsCore (`GoalFileStore(location: .shared).mutate`): 5 целей —
  «Это пример — удали меня и добавь свои» (−2 дня), «Купить билеты в театр»
  (сегодня), «Позвонить маме» (завтра), «Записаться к стоматологу» (+5 дней),
  «Идея: сделать рамку для фотографий» (без даты). Это примеры для первого
  запуска; удаляются в редакторе как обычные строки.

## Если виджет не появился или пустой (лестница Q3)

Полная версия — docs/research/widgetkit-macos-tech.md Q3, идти сверху вниз:

1. Запустить приложение (scripts/open.sh) — PlugInKit находит расширение.
2. Подождать ~30 c, снова открыть галерею, найти «Цели».
3. pluginkit -m -p com.apple.widgetkit-extension -v | grep -i goals — нужна
   строка со знаком +; все копии: pluginkit -mAvvv -i com.andrway.goals.widget
   (с -D видны все физические копии).
4. Не выбрано: pluginkit -e use -i com.andrway.goals.widget
5. Перезапустить приложение; изменить цель — приложение вызовет reload.
6. Стабильный путь: ставить только scripts/install.sh в ~/Applications;
   регистрации на хэши DerivedData в build/ устаревают после чистых сборок.
7. Дубли убрать: pluginkit -r /path/to/OldApp.app/Contents/PlugIns/GoalsWidget.appex;
   добавить обратно: pluginkit -a ~/Applications/Goals.app/Contents/PlugIns/GoalsWidget.appex;
   lsregister -u /path/to/OldApp.app меняет базу регистраций — осознанно.
8. Вручную: killall chronod (демон перезапустится сам).
9. Остался в pending-списке chronod (defaults read com.apple.chronod) после
   шага 8 — это упаковка/подпись, идти в Q2 ниже, а не удалять plist.
10. Выход из системы и вход — последний рубеж.

### Риск Q2: общий файл без sandbox/App Group — не проверено на этой машине

V1 задуман без песочницы и entitlements (ad-hoc подпись): приложение и
расширение одного пользователя напрямую читают один goals.json. На этой
машине это не доказано: все проверенные установленные appex оказались
песочными с App Group, а chronod в чужом опыте не доводил такой виджет до
галереи. Главный риск проекта; решается только первым размещением на столе.
Диагностика: sandbox deny(1) по goals.json в логах (predicate — Q2);
нет отказов и цель видна при закрытом приложении — схема работает.

Fallback A при отказе: песочным сделать только appex; общий App Group с
префиксом команды (TEAMID.group.…, без регистрации и provisioning profile —
но macOS сверяет префикс с командой подписи, ad-hoc не подходит) — при этом
group.com.andrway.goals в GoalsCore придётся заменить на team-префиксный id;
подписать app+appex командой (DEVELOPMENT_TEAM, automatic signing); файл
переезжает в контейнер группы, StoreLocation этот путь уже умеет.
Статус на 2026-12-16: размещение на столе ещё не выполнено, поэтому абзац
остаётся предупреждением, а не фактом, — заменить его фактом можно только
после первого размещения виджета пользователем (см. «Статус проверки»).

## Архитектура

| Путь | Назначение | Кто меняет |
|---|---|---|
| project.yml | источник правды XcodeGen: цели, пакеты, bundle id, подпись | владелец; после правки `xcodegen generate` |
| Config/*.plist, Goals.xcodeproj | сгенерированные plist и проект | никто руками |
| App/ | приложение «Цели»: редактор, goals://editor, goals://add | разработка приложения |
| GoalsWidget/ | WidgetBundle, TimelineProvider, switch размеров, containerBackground | разработка виджета |
| Packages/GoalsCore | модель, JSON-хранилище, сортировка/статусы, даты из Foundation, deep links, WidgetReloader kind "GoalsWidget" | ядро, редко и с тестами |
| Packages/WidgetViews | представления 4 размеров, ToggleGoalDoneIntent, сэмплы, каталоги ru/en, PNG-тесты | представления виджета |
| scripts/ | build/install/open/logs/make-icon/verify | любой, аккуратно |
| docs/research/ | UX-спецификация (нормативна) + технический обзор Q1–Q8 | новые решения — сюда |

Поток данных: редактор → goals.json (атомарно, под блокировкой; все записи —
через `GoalStoring.mutate`, у `GoalFileStore` — под замками) →
reloadTimelines(ofKind: "GoalsWidget") → провайдер читает файл и строит
timeline: запись «сейчас» + на ближайшие 7 полночей, каждая со своим
снимком (даты «сегодня/завтра/просрочено» пересчитываются к сроку), policy
`.atEnd`. Снимок запрашивается с лимитом 12
(`GoalsTimelineProvider.snapshotLimit`) — XL показывает до 8 dated + 4
undated строк. Интерактивность задаёт одна константа
`GoalsWidgetEntryView.interactiveFamilies` = [.systemMedium, .systemLarge,
.systemExtraLarge]; у small toggle нет, и весь виджет открывается через
`widgetURL goals://editor`.
Toggle в виджете → тот же код меняет isDone в goals.json → reloadTimelines;
приложение открывать не нужно. Представление рендерится только из записи
timeline: без чтения файла, сети и «текущего» Date() внутри view.

Идентификаторы: app com.andrway.goals, расширение com.andrway.goals.widget,
kind "GoalsWidget" (`WidgetReloader.kind`; ключ самого виджета в
GoalsWidget.swift — `StaticConfiguration(kind: WidgetReloader.kind, …)`),
схема URL goals, имя везде «Цели». Видимое имя и описание виджета —
ключи каталога GoalsWidget: `widget.displayName` (ru «Цели» / en “Goals”)
и `widget.description` (ru «Список ваших целей и сроков» / en “Your goals
and due dates”).

Почему synced folders + XcodeGen: цели App/ и GoalsWidget/ — synchronized
folders Xcode, новые .swift подхватываются без перегенерации и правок
pbxproj; plist лежат вне папок синхронизации (Config/), чтобы не
дублироваться. project.yml — единственный источник конфигурации целей.

Почему без App Group в v1: без песочницы оба процесса пишут один файл в
Application Support, а group.* для ad-hoc подписи не выдать (нужна команда
и/или профиль). При этом StoreLocation на macOS считает группу доступной,
только если entitlement реально есть в процессе (проверка SecTask,
подтверждена пробным бинарём): голая формула containerURL в бесправном
процессе врёт и уводила бы в несуществующий путь. Обратная сторона — Q2.

## Разработка

```bash
scripts/build.sh            # Debug; CONFIG=Release — релизная сборка
DERIVED_DATA_PATH=build/DerivedData-<agent> scripts/build.sh
swift test --package-path Packages/GoalsCore --scratch-path build/scratch-core-<agent>
swift test --package-path Packages/WidgetViews --scratch-path build/scratch-widgetviews-<agent>
xcodegen generate           # после любой правки project.yml
```

Правила: Swift 5 language mode (проект 5.0, пакеты tools 5.9/.v5, строгая
конкурентность minimal); строки только через String Catalogs ru+en с
plural-вариациями (UX §5), даты — только из DateText/Foundation, никогда
вручную в UI; Config/*.plist и pbxproj руками не трогать; не запускать и
не ставить приложение из build/ (только install.sh в ~/Applications).

Сменить bundle id/имя: менять PRODUCT_BUNDLE_IDENTIFIER и
CFBundleDisplayName в project.yml у обеих целей (и CFBundleURLName схемы
goals), затем xcodegen generate + полная пересборка; смена id создаст
вторую регистрацию виджета (шаг 7 лестницы выше). Иконка перерисовывается
целиком и детерминированно, только CoreGraphics: swift scripts/make-icon.swift
(по умолчанию пишет в App/Resources/Assets.xcassets/AppIcon.appiconset).

## Roadmap

- iOS: App Group обязательна, подпись командой; GoalsCore и WidgetViews уже
  объявляют iOS 17 — нужны только iOS-app и WidgetKit-таргет поверх тех же
  пакетов. На iOS только зарегистрированная group.… в provisioning profile,
  team-префиксы не поддерживаются.
- Вне v1: menu bar extra / launch-at-login, iCloud-синхронизация,
  повторяющиеся цели, напоминания/уведомления, приоритеты/теги/категории,
  поиск, ручная сортировка, кастомные темы.

## Статус проверки

Заполнено интегратором 2026-12-16 по фактическим прогонам на этой машине
(Xcode 27.3, XcodeGen 2.49.0). Непроверенное честно помечено «не проверено».

Проверено автоматически:

- Тесты: GoalsCore 47/47 (включая новый протокольный тест mutate), WidgetViews
  13/13, редакторские scratch-тесты EditorModel 9/9 (копия EditorModel.swift
  синхронизирована в scratch-пакет редактора и прогнана там).
- `scripts/verify.sh` (до установки): SUMMARY PASS=5 FAIL=0 WARN=1 — шаги
  пройдены: тесты обоих пакетов, сборка с вложенным appex, entitlements без
  app-sandbox, Metadata.appintents найден; WARN шага 5 — виджет ещё не был
  установлен/зарегистрирован на тот момент.
- Release-сборка: `CONFIG=Release DERIVED_DATA_PATH=build/DerivedData-integrator
  scripts/build.sh` → `** BUILD SUCCEEDED **`, строк warning:/error: нет
  (предупреждение switch в GoalsWidgetEntryView устранено plain `default:`).
- Подпись: `codesign --verify --deep --strict` на Release Goals.app — valid;
  entitlements app и appex пусты: нет app-sandbox и нет get-task-allow
  (для этого в project.yml добавлен `CODE_SIGN_INJECT_BASE_ENTITLEMENTS: "NO"`
  — иначе Xcode инжектил get-task-allow=true даже в Release).
- Снимки: 40 PNG в `build/snapshots/widget/` перегенерированы `swift test`.
  Интегратор открыл large-populated-light.png (5 upcoming-строк + hairline +
  2 выполненных — раньше скрывались при 5 активных; «Сегодня» основным
  цветом обычным начертанием) и large-allDone-dark.png (центрированное
  «Всё сделано / 3 выполнены» на тёмном фоне) — соответствуют addendum §9.

Проверено на установленной копии:

- Установка: `scripts/install.sh <Release Goals.app>` скопировал приложение
  в ~/Applications/Goals.app. poll pluginkit внутри install.sh за 15 с запись
  не нашёл (NOT FOUND) — см. ниже.
- Stale-регистрации: удалены 5 копий из build/DerivedData* (pluginkit -r +
  lsregister -u каждой); после чистки lsregister видит ровно одну копию —
  ~/Applications/Goals.app и один appex под ним.
- pluginkit: записей com.andrway.goals.widget НЕТ ни после `pluginkit -a`, ни
  после `pluginkit -e use`, ни после запуска приложения (Q3 шаг 1–4 сделан;
  шаг 8 killall chronod агенту запрещён правилами — это ручной шаг владельца).
  При этом chronod получил LNMetadataChangedNotification с com.andrway.goals
  при установке и запуске. Итог: попадание в галерею — не проверено.
- Данные: goals.json не существовал; интегратор засеял 5 целей через
  GoalsCore mutate (см. «Данные») — файл создан процессом без entitlements.
- Запуск: `scripts/open.sh` поднял установленное приложение (pgrep Goals —
  PID найден, путь /Users/andrway/Applications/Goals.app/Contents/MacOS/Goals);
  в логах (нужен --info): `Goals […] [com.andrway.goals:editor] Editor loaded
  5 goals`.

Не проверено (честно):

- Редактор визуально НЕ проверен агентом: CGPreflightScreenCaptureAccess()
  вернул false, поэтому скриншот окна не делался (правило: не триггерить
  разрешение). Клавиатурный проход редактора (⌘N/Enter/Esc/Tab) и визуальная
  проверка окна — за владельцем.
- Виджет на рабочем столе/Notification Center не размещался — не проверены:
  появление в галерее (Q3), совместный файл без sandbox в живом виджете (Q2),
  работа toggle-кружка из настоящего виджета, точные размеры macOS в точках
  (Q1; снапшот-константы в тестах — iOS-заменители).
- Нужно ручное подтверждение владельца: поставить «Цели» на стол по шагам
  выше и сообщить, виден ли список и работает ли кружок-toggle.
