[English](README.md) · **Русский**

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

![Демо «Целей» — анимированная GIF](docs/assets/goals-launch.ru.gif)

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
  появляется настоящий DatePicker. Это осознанное отступление от §4.3
  («пикер показывает пусто»): у SwiftUI на macOS нет DatePicker с
  необязательной датой — инициализаторов с Binding<Date?> нет в SDK вообще
  (проверено по SwiftUI.swiftinterface macOS 27.3), nil в непустом binding
  показал бы дату-заглушку. Кнопка очистки даты (date.clear, ×) видна только
  когда дата задана; пустая строка без текста и даты при потере фокуса
  удаляется молча. Выполненные — в свёрнутой секции «Выполненные · N»,
  в редакторе перечёркнуты, в виджете — без зачёркивания. Автосейв
  не позже 300 мс + перезагрузка виджетов; автосейв никогда не
  переписывает текст строки, которую сейчас редактируют: пробелы по
  краям (в т.ч. только что набранный пробел между словами) сохраняются
  локально во время ввода и обрезаются только в хранилище; закрытие окна не завершает app
  (одна сцена `Window` + `applicationShouldTerminateAfterLastWindowClosed`
  = false: без делегата SwiftUI завершает приложение при закрытии единственного
  окна `Window` — измерено на scratch-приложении, см. «Статус проверки»).
  Перезагрузка виджетов после автосейва немедленная, плюс одна отложенная
  (~2 с после последней правки, предыдущая отменяется при новых правках):
  chronod душит серии reload-запросов в foreground
  (`externalRequestTimelineReloadFilter … Throttling`), и без хвостового
  reload виджет после быстрой серии toggle мог остаться на промежуточном
  состоянии; при уходе приложения в неактивное состояние после свежего
  сейва — ещё один reload сразу (`handleResignActive`).
- Если goals.json не читается (битый файл), редактор показывает сверху
  немодальную плашку «Файл целей повреждён и не прочитан — список пуст…»
  (ключ editor.store.corrupt, ru/en; закрывается кнопкой «Скрыть»), список
  пуст, редактирование работает, в лог пишется error. Ядро перед первой
  перезаписью сохраняет копию повреждённого файла рядом
  (`goals.json.corrupt-<дата и время>`).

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
| Tab / ⇧Tab | стандартный обход фокуса системы: текст → следующее поле строки |

Как реализовано: Return/Esc/Backspace — `.onKeyPress` на TextField
(`axis: .vertical`): Return возвращает `.handled`, то есть переноса строки
не вставляет; ⌘N — `keyboardShortcut` кнопки тулбара при убранном пункте
меню «Новое окно» (`CommandGroup(replacing: .newItem)`). Отдельной
обработки Tab/⇧Tab нет — это штатный key loop macOS, а не «текст → дата →
следующая строка» из §4.4. Весь клавиатурный поток агентом **не проверен**
(синтетический ввод запрещён правилами) — в списке «Не проверено» ниже.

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
CONFIG=Release DERIVED_DATA_PATH=build/DerivedData-sandbox-fix scripts/build.sh
scripts/install.sh build/DerivedData-sandbox-fix/Build/Products/Release/Goals.app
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

Побочный эффект любой сборки: `xcodebuild` регистрирует собранную копию
(и её appex) в LaunchServices/PlugInKit (шаг RegisterWithLaunchServices).
Копии под build/ никогда не запускаются оттуда (правила AGENTS.md), но в
`pluginkit -m -D -p com.apple.widgetkit-extension -v` они видны, а
PlugInKit выбирает по времени регистрации. Поэтому: последней командой всегда
`scripts/install.sh <путь собранного Goals.app>` (~/Applications становится
самой свежей регистрацией), а устаревшие копии убирать
`pluginkit -r <Path>` (install.sh и verify.sh шаг 5 печатают список и
команду, ничего не удаляя). Запуск приложения это не ломает: LaunchServices
для bundle id и схемы goals:// предпочитает ~/Applications/Goals.app
(проверено `NSWorkspace.urlForApplication`, 2026-12-16).

verify.sh как реализован (шапка скрипта — источник правды): шаг 1 —
`swift test` пакетов GoalsCore и WidgetViews (scratch `.build-verify` внутри
каждого пакета) плюс `xcodebuild test` хостируемого теста приложения
GoalsTests (модель редактора, 33 теста; derived data build/DerivedData-verify); шаг 2 — `scripts/build.sh` с
`DERIVED_DATA_PATH=build/DerivedData-verify`, требуется Goals.app с вложенным
`GoalsWidget.appex`; шаг 3 — entitlements по S1 (FAIL, если appex без
app-sandbox=true, если приложение с app-sandbox или Release-сборка
несёт get-task-allow; печатается Identifier); шаг 4 — наличие
`Metadata.appintents` в appex; шаг 5 — регистрация в pluginkit (WARN, если
приложение ещё не установлено, и WARN на каждую регистрацию вне
~/Applications/Goals.app); шаг 6 — информационные логи за 10 минут
(процесс GoalsWidget, chronod с нашим bundle id, sandbox deny по goals.json;
никогда не FAIL). Скрипт ничего не ставит и не запускает; выход ненулевой
только при FAIL.

Снимки виджетов лежат в `build/snapshots/widget/` (56 PNG: 4 размера ×
7 состояний × светлая/тёмная тема; генерируются ImageRenderer-тестами
WidgetViews на настоящих кадрах macOS — small 164×164, medium 344×164,
large 344×344, extraLarge 704×344, все углы 27.88; измерено по именам
файлов chronod 2026-12-16 на macOS 27.2.1, см. Q1 в
`docs/research/widgetkit-macos-tech.md`. iOS-размеры 170×170 / 364×170 /
364×382 / 795×379 остались только комментарием в тестах).
На истинных кадрах полные стеки (XL: 8 датированных + подпись + подвал;
large: 6 upcoming + 2 выполненных + подвал) упирались в ноль запаса
против отступа 12 pt, поэтому подвал «+ N ещё» теперь скрывается ровно
для этих полных стеков (правила GoalsLayout, покрыты юнит-тестами;
число активных по-прежнему показывает чип в шапке). Тесты не доказывают попадание виджета в галерею — это только
ручная установка на стол.

Примечание к логам: строка «Editor loaded N goals» пишется уровнем Info,
поэтому `log show` её не покажет без флага `--info` (или `--debug`).

## Данные

- Путь: ~/Library/Containers/com.andrway.goals.widget/Data/Library/Application Support/Goals/goals.json,
  рядом служебный goals.json.lock: стор живёт в sandbox-контейнере
  виджетного расширения (дизайн S1, см. «Риск Q2» ниже). Песочный виджет
  видит его как свой Library/Application Support, непесочное приложение
  пишет по тому же физическому пути по конвенции (StoreLocation.shared:
  App Group → собственный контейнер процесса с app-sandbox → контейнер
  виджета). Каталог создаётся кодом при доступе (directoryURL). OLD-путь
  ~/Library/Application Support/Goals/ больше не используется.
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
  запуска; удаляются в редакторе как обычные строки. В фикс-волне 2b (S1)
  файл перенесён из старого пути в контейнер виджета, старый .lock удалён
  (см. «Статус проверки»).

## Если виджет не появился или пустой (лестница Q3)

Полная версия — docs/research/widgetkit-macos-tech.md Q3, идти сверху вниз:

1. Запустить приложение (scripts/open.sh) — PlugInKit находит расширение.
2. Подождать ~30 c, снова открыть галерею, найти «Цели».
3. pluginkit -m -p com.apple.widgetkit-extension -v | grep -i goals — плохи
   маркеры `-` (ignore), `=` (superseded), `!` (только для отладчика);
   на этой машине у установленного расширения маркера нет вовсе, и chronod
   его всё равно загружает (проверено 2026-12-16). Все копии:
   pluginkit -mAvvv -i com.andrway.goals.widget, а физические копии (в том
   числе под build/) — pluginkit -m -D -p com.apple.widgetkit-extension -v.
   Копии под build/ появляются от каждой сборки — убрать pluginkit -r <Path>.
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

### Q2 разрешён дизайном S1 (2026-12-16): pkd отклонял непесочный appex

V1 (appex без песочницы) на этой машине не заработал: pkd отверг
расширение ещё до chronod — строка системного лога:
`rejecting; Ignoring mis-configured plugin at [~/Applications/Goals.app/Contents/PlugIns/GoalsWidget.appex]: plug-ins must be sandboxed`.
То есть любой plug-in на macOS обязан нести entitlement
`com.apple.security.app-sandbox`, иначе PlugInKit его не регистрирует —
схема «оба процесса непесочные, один файл» нежизнеспособна.

Дизайн S1 (фикс-волна 2b): песочным становится только расширение (в его
entitlements единственный ключ — app-sandbox=true), приложение остаётся
непесочным (как Stats/Todoist на этой машине), подпись по-прежнему
ad-hoc без команды. Общий стор переехал в sandbox-контейнер расширения:
`~/Library/Containers/com.andrway.goals.widget/Data/Library/Application Support/Goals/goals.json`.
Песочный виджет обращается к нему как к своему Library/Application
Support, непесочное приложение пишет по тому же физическому пути по
конвенции (StoreLocation.shared; порядок: App Group → собственный
контейнер процесса с app-sandbox → контейнер виджета). Ветка App Group
в коде сохранена для будущего iOS/App Store варианта с командной
подписью; Fallback A (team-префиксный App Group) для macOS больше не
нужен, пока размещение не докажет обратное.

Проверено на этой машине (детали — «Статус проверки»): pluginkit
регистрирует расширение из ~/Applications; chronod сам запускает
процесс виджета; провайдер читает мигрировавший стор (active=5,
storeFailure=none) и строит timeline успешно. Не проверено: появление
в галерее, первое размещение на столе, живой toggle из размещённого
виджета — это ручные шаги владельца.

## Архитектура

| Путь | Назначение | Кто меняет |
|---|---|---|
| project.yml | источник правды XcodeGen: цели, пакеты, bundle id, подпись | владелец; после правки `xcodegen generate` |
| Config/*.plist, Goals.xcodeproj | сгенерированные plist и проект | никто руками |
| App/ | приложение «Цели»: редактор, goals://editor, goals://add | разработка приложения |
| AppTests/ | хостируемые тесты модели редактора (цель GoalsTests) | тесты приложения |
| GoalsWidget/ | WidgetBundle, TimelineProvider, switch размеров, containerBackground | разработка виджета |
| Packages/GoalsCore | модель, JSON-хранилище, сортировка/статусы, даты из Foundation, deep links, WidgetReloader kind "GoalsWidget" | ядро, редко и с тестами |
| Packages/WidgetViews | представления 4 размеров, ToggleGoalDoneIntent, сэмплы, каталоги ru/en, PNG-тесты | представления виджета |
| scripts/ | build/install/open/logs/make-icon/verify | любой, аккуратно |
| docs/research/ | UX-спецификация (нормативна) + технический обзор Q1–Q8 | новые решения — сюда |

Поток данных: редактор → goals.json (атомарно, под блокировкой; все записи —
через `GoalStoring.mutate`, у `GoalFileStore` — под замками) →
reloadTimelines(ofKind: "GoalsWidget") → провайдер читает файл и строит
timeline (`GoalTimeline.entries` в GoalsCore): запись «сейчас» + на ближайшие 7 полночей, каждая со своим запись «сейчас» + на ближайшие 7 полночей, каждая со своим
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

Почему без App Group (дизайн S1): pkd требует песочность plug-in-ов, но
App Group с префиксом команды для ad-hoc подписи не выдать (macOS
сверяет префикс с командой, нужна команда и/или профиль), а обычный
group.* вне App Store требует регистрации. Поэтому общий стор живёт в
sandbox-контейнере виджетного расширения, а приложение адресует его по
конвенции пути. При этом StoreLocation на macOS считает группу
доступной, только если entitlement реально есть в процессе (проверка
SecTask, подтверждена пробным бинарём): голая формула containerURL в
бесправном процессе врёт и уводила бы в несуществующий путь. Ветка App
Group сохранена в коде для будущего командного/iOS варианта и
приоритетна, если entitlement появится.

## Разработка

```bash
scripts/build.sh            # Debug; CONFIG=Release — релизная сборка
DERIVED_DATA_PATH=build/DerivedData-<agent> scripts/build.sh
swift test --package-path Packages/GoalsCore --scratch-path build/scratch-core-<agent>
swift test --package-path Packages/WidgetViews --scratch-path build/scratch-widgetviews-<agent>
xcodebuild test -project Goals.xcodeproj -scheme Goals -destination 'platform=macOS' -derivedDataPath build/DerivedData-<agent>-tests  # GoalsTests (hosted)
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

Обновлено интегратором фикс-волны 2b (дизайн S1) 2026-12-16 по
фактическим прогонам на этой машине (Xcode 27.3, XcodeGen 2.49.0).
Раздел v1 заменён: непесочный appex v1 не регистрировался в pluginkit —
pkd отклонял его как mis-configured plug-in (см. «Риск Q2» ниже).
Непроверенное честно помечено «не проверено».

Проверено автоматически:

- Тесты: GoalsCore 65/65 (включая GoalTimeline: 8 записей, полуночи,
  23-часовой DST-день, сдвиг «завтра → сегодня»; lenient decoding:
  недостающие поля не роняют список), WidgetViews 13/13
  (56 PNG-снимков), GoalsTests 28/28 (хостируемый таргет модели
  редактора). В StoreLocationTests —
  все ветки порядка S1 через инжектируемые пробы (App Group / свой
  контейнер песочного процесса / контейнер виджета по конвенции) и
  чистый построитель пути с временным домом; ни один тест не пишет в
  реальный ~/Library (старый тест, создававший каталог под реальным
  ~/Library/Application Support, заменён — обоснование в файле теста).
- `scripts/verify.sh` (до установки): SUMMARY PASS=7 FAIL=0 WARN=1 —
  тесты обоих пакетов, сборка с вложенным appex, шаг 3 по S1 (appex
  несёт только app-sandbox=true; у приложения entitlements пусты;
  get-task-allow отсутствует даже в Debug-сборке шага 2),
  Metadata.appintents найден; WARN шага 5 — приложение ещё не было
  установлено.
- Release-сборка: `CONFIG=Release
  DERIVED_DATA_PATH=build/DerivedData-sandbox-fix scripts/build.sh` →
  `** BUILD SUCCEEDED **`, строк warning:/error: нет.
- Подпись (Release): appex — только
  `com.apple.security.app-sandbox = true`; приложение — entitlements
  пусты (нет app-sandbox и нет get-task-allow);
  `codesign --verify --deep --strict` — valid.

Проверено на установленной копии (~/Applications/Goals.app, S1):

- Установка: `scripts/install.sh build/DerivedData-sandbox-fix/Build/Products/Release/Goals.app`
  — FOUND в poll pluginkit внутри install.sh; `pluginkit -mAvvv -i
  com.andrway.goals.widget` показывает ровно 1 плагин, Path под
  ~/Applications, Display Name «Цели». Последняя pkd-строка
  «plug-ins must be sandboxed» — 11:40:47 по старой установленной
  копии (до перестановки); после установки 11:41:02 таких строк нет
  (только precedent/tie-breaker по дублирующим build-копиям).
- chronod сам запустил процесс GoalsWidget (PID 49134, appex из
  ~/Applications) после перезагрузки виджетов из редактора;
  провайдер в песочном процессе: `timeline request
  family=systemLarge entries=8 active=5 overdue=1 storeFailure=none`;
  у chronod — `Request ended for GoalsWidget:systemLarge:(noIntent) -
  success` и `Batch end - success` (также systemMedium). Строк
  extensionsPendingDescriptorRefetch и «not entitled» в сканах за
  5 минут нет; sandbox deny по goals.json нет. То есть песочный виджет
  прочитал мигрировавший стор из своего контейнера и построил timeline.
- Контейнер: `~/Library/Containers/com.andrway.goals.widget/` на этой
  машине существовал ДО запуска фикс-волны 2b (metadata plist и скелет
  Data — с 11:25; кто его создал, в этом прогоне не установлено).
  Приложение при первом запуске по новому пути напечатало `Editor
  loaded 0 goals` и само создало `Data/Library/Application
  Support/Goals/` с пустым goals.json и .lock внутри существующего
  контейнера. Прямой запуск appex-бинарника дал «An XPC Service cannot
  be run directly», но между листингами до/после него metadata plist
  контейнера вырос (665 → 31180 байт, 11:41) без строк ошибок
  containermanagerd — система приняла/обновила контейнер на месте.
  Не проверено: принятие системой «голого» каталога, созданного
  приложением там, где системного контейнера никогда не было.
- Данные: посеянный ещё при v1 файл (5 целей) перенесён в контейнер
  виджета, старый goals.json.lock удалён; перезапуск — `Editor loaded
  5 goals`; после всех прогонов стор цел (те же 5 целей). Приложение
  оставлено запущенным.

Ревью «review-app» (2026-12-16; сборка
`CONFIG=Release DERIVED_DATA_PATH=build/DerivedData-review-app scripts/build.sh`
— `** BUILD SUCCEEDED **`, строк warning:/error: нет):

- Модель редактора проверена тестами во временном SwiftPM-пакете (копия
  App/Model/EditorModel.swift поверх GoalsCore по абсолютному пути; в репо
  тестов приложения по-прежнему нет): 28/28 — слияние с toggle виджета
  (upsert текста сохраняет isDone из сторы; явный toggle редактора выигрывает;
  изменения других целей не затираются), пустые/пробельные строки не
  сохраняются, удаление пишется сразу, debounce схлопывает очередь в один
  mutate, ошибки записи остаются в очереди, reloadFromStore не мешает правкам,
  goals://add, плашка о битом файле. Два дефекта найдены и исправлены в App/
  (см. отчёт ревьюера): debounce возвращал старый текст в очищенную строку
  существующей цели; удаление строки оставляло editingRowID.
- Метка секции «Выполненные · N» рендерилась как сырой ключ
  (`Text("editor.section.done \(n)")` ищет ключ «editor.section.done %lld»,
  которого в каталоге нет) — исправлено через String(format:) по ключу
  каталога (так же, как widget.more в WidgetViews).
- Окно: на scratch-приложении с той же структурой сцены (SwiftUI, macOS
  27.2.1) измерено: `WindowGroup` + `onOpenURL` + `openWindow(id:)`
  открывала **по два лишних окна на каждый deep link** (плюс второе окно на
  холодном запуске по URL); `Window` + делегат с
  `applicationShouldTerminateAfterLastWindowClosed` = false: один deep link —
  одно окно, закрытие не завершает процесс, клик по Dock (reopen) и deep link
  снова открывают окно. Это измерение scratch-приложения, не приложения
  «Цели» — на «Цели» поведение окна **не проверено**.

Финал интегратора (2026-12-16, после трёх ревью): все сборки и тесты
сначала, затем убраны все регистрации виджета под build/
(`pluginkit -r` ×6 + `lsregister -u`), и `scripts/install.sh` с финальной
Release-копией — последним build-действием. После этого:
`pluginkit -mAvvv -i com.andrway.goals.widget` — ровно 1 плагин, Path под
~/Applications; счётчик регистраций с «Widgets/build/» — 0. Приложение
перезапущено (`scripts/open.sh`, оставлено запущенным), chronod запустил
процесс из ~/Applications (`.../Applications/Goals.app/.../GoalsWidget`),
провайдер ответил там `timeline request family=systemLarge entries=8
active=1 overdue=0 storeFailure=none` (в сторе после прежних живых
toggle-тестов 1 активная undated цель и 4 выполненные); строк pkd
«rejecting» за последние 5 минут нет. Финальный `scripts/verify.sh` — SUMMARY PASS=9 FAIL=0 WARN=2 (оба WARN —
устаревшие регистрации под build/ из самих сборок verify; убраны чисткой
выше, повторный запрос pluginkit вслепую после установки — 0, см. выше).
C1-доказательство: в
`Metadata.appintents/extract.actionsdata` финального Release appex —
`"isDiscoverable":false`, `"isDiscoverable": true` отсутствует.
`codesign --verify --deep --strict` финальной копии — valid; appex несёт
только app-sandbox=true, у приложения entitlements пусты.

Калибровочный проход интегратора (2026-12-16): когда владелец разместил
виджет, chronod сам записал настоящие кадры macOS в именах файлов кэша
(`~/Library/Containers/com.andrway.goals.widget/Data/SystemData/`
`com.apple.chrono/{timelines,snapshots,placeholders}/GoalsWidget/`,
например `systemExtraLargeLandscape704.00w-344.00h-27.88r-….chrono-timeline`;
интегратор перепроверил листингом каталога). Снапшот-константы переключены
на эти кадры (MacOSSnapshotFrame в WidgetSnapshotTests), все 56 PNG
перерендерены и просмотрены глазами (populated/dense/longText/manyOverdue
всех размеров, светлая+тёмная на dense): клиппинга нет; medium/small и
строки не менялись, подвал убран только на полных стеках XL/large (см.
выше). Тесты: GoalsCore 65, WidgetViews 15, GoalsTests 33 — все зелёные;
`scripts/verify.sh` — SUMMARY PASS=9 FAIL=0 WARN=2 (WARN — регистрации
под build/ от самих сборок verify); Release-сборка без warning:/error:
строк, entitlements без изменений (appex только app-sandbox, у приложения
пусто). После verify — LaunchServices-гигиена в заданном порядке
(`pluginkit -r` всех build-копий + `lsregister -u` всех Goals.app под
build/, затем `scripts/install.sh` последним build-действием): ровно
1 плагин под ~/Applications, счётчик «Widgets/build/» — 0, приложение
перезапущено `scripts/open.sh` (оставлено запущенным из ~/Applications),
chronod перезагрузил размещённый systemLarge из установленной копии
(`timeline request family=systemLarge entries=8 … storeFailure=none`),
строк pkd «rejecting» по нашему bundle id нет. Там же добавлен хвостовой
reload (см. «Возможности»): немедленный reload после каждого сейва
сохранён, плюс один отложенный ~2 с после последней правки и один при
resign-active после свежего сейва.

Не проверено (честно; ручные шаги владельца — раздел «Добавить виджет
на рабочий стол» выше):

- Появление «Цели» в галерее виджетов и размещение на рабочем
  столе/Notification Center агентом не проверены (API нет, ввод с
  клавиатуры/мыши запрещён правилами). chronod строит timeline по
  запросу, но видимость в галерее — отдельный шаг.
- Работа toggle-кружка из настоящего размещённого виджета не
  проверена (Metadata.appintents в appex присутствует, живой тап —
  нет).
- Редактор визуально и клавиатурно агентом не проверен (как и при v1:
  скриншот окна не делался, чтобы не триггерить разрешение захвата
  экрана).
- Точные размеры macOS в точках (Q1): КАЛИБРОВАНО 2026-12-16 — кадры
  измерены самой системой (имена файлов chronod при размещённом виджете,
  macOS 27.2.1), снапшот-константы в тестах — настоящие macOS-кадры.
  Оговорка: Apple размеры не публикует, на других версиях macOS/экранах
  кадры могут отличаться (iOS-числа в тестах — только комментарий).
- Известный отложенный риск v1: dueDate хранится как момент локальной
  полуночи, поэтому смена часового пояса может сдвинуть цель на ±1 день.
  Не проверено и не чинится в v1 (нужен переход на календарную дату без
  времени).
## Лицензия

MIT. См. [LICENSE](LICENSE).
