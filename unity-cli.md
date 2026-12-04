# Unity CLI — приёмы и подводные камни

Справка к разделу «Разработка игр (Unity)» в `~/.claude/CLAUDE.md`. Версия: утилита 1.0.1, пакет `com.unity.pipeline` 1.0.0 (сверено с заметками к выпускам docs.unity.com/en-us/unity-cli/release-notes и проверено на Auto Battler Arena).

## Версии и обновление
- Утилита: `unity --version`, обновление — `unity self-update`. Пакет в проекте: `unity pipeline editors` (`pipelineVersion`, `updateAvailable`), `unity pipeline list-versions`, обновление — `unity pipeline upgrade` (печатает сводку изменений по версиям — читать).
- После `upgrade` Unity без фокуса не перечитывает `manifest.json`: `script eval 'UnityEditor.PackageManager.Client.Resolve(); return 0;'` → `unity status --until-ready` → проверить `Packages/packages-lock.json`.
- Новый проект: `unity projects create <имя> --no-cloud` добавляет пакет сам (`--bare` — без него); в существующий — `unity pipeline install`.

## Команды и вывод
- Команды сгруппированы: `unity command <группа> <имя>` (`editor status`, `editor.playmode start`, `script eval`, `console get`, `capture game_view`, `test run`, `asset create`, `component set_field`, `scene save`…). Параметры — **kebab-case**, неизвестные параметры отвергаются. Свои `[CliCommand]` проекта — в группе `global`, вызываются по имени (`unity command play_readiness`).
- Найти команду: `unity command --detail compact` (весь список одной строкой на команду), `unity command --query <слово>`, параметры — `unity command <группа> <имя> --help`.
- `--result-only` — только результат; `--format json|tsv|ndjson`. `unity command ... | head` обрывает соединение, и Unity пишет ошибки Pipeline — длинный вывод сохранять в файл в scratchpad, а не резать пайпом.
- Таймауты у каждой команды свои (тесты — 10 мин); `--timeout` — только целые секунды.
- Долгие команды — `--detach` → `unity job wait|status|cancel <id>`.
- Модальный диалог блокирует редактор (код 18 `AWAITING_INPUT`): `unity command editor dialog` — посмотреть, `editor dialog answer <id> <кнопка>` — ответить.
- Коды выхода: 0 ок, 6 ошибка компиляции / провал eval, 8 тесты упали (`unity test`), 11 не Unity-проект, 12 редактор не ответил, 14 таймаут редактора, 17 редактор занят (компиляция, Safe Mode), 18 модальное окно.
- Два открытых редактора → `AMBIGUOUS_EDITOR`. Лечится `env.UNITY_PROJECT_PATH` в `.claude/settings.json` проекта (или `--project-path` / `--pid` / `--port`).

## Состояние редактора
- `unity status --until-ready` ждёт `ready` (по умолчанию до 300 с). `unity status --json` — в Play Mode есть `frameCount` и `playerLoopTicking` (идут ли кадры).
- `unity recompile` — перекомпиляция без фокуса: код 0 / 6 ошибки / 12 нет редактора, `--strict` — падать и на предупреждениях.
- Консоль: `unity command console get --result-only` (есть `tail`, фильтр уровня, курсор), `console status` — флаг ошибки компиляции и счётчики.

## `script eval`
- В 1.0 поддерживает `using`, `await`, целые скрипты; код из файла — `--file <путь>` (замена `eval_file`). `--auto-import true` сам добавляет `using`; `--dry-run true` — только компиляция; `--internals true` — доступ к internal API Unity.
- Возвращает значение выражения как результат (без обёртки success/output); провал — код выхода 6.
- `script run --file ... ` — компиляция файла в памяти без перезагрузки домена и запуск статического метода: для массовой сборки сцен и UI.
- Таймаут главного потока: долгие операции (`SwitchActiveBuildTarget`, запрос сразу после `DeleteAsset`) — через `EditorApplication.delayCall += () => ...` и опрос результата; после изменений ассетов ждать `ready` + `compiling: false`.
- Для повторяющихся проверок состояния игры — своя команда `[CliCommand]`, а не длинный eval.
- Ссылку на ScriptableObject, созданный в том же вызове, назначать после `LoadAssetAtPath`. `EditorSceneManager.OpenScene` выгружает неиспользуемые ассеты — загружать их уже **после** `OpenScene`, после сохранения проверять поле в файле сцены.

## Play Mode и ввод
- `editor.playmode start` сам включает Run In Background до выхода из Play Mode (в сборки не попадает).
- Ввод: `runtime simulate_key`, `runtime simulate_pointer`; `runtime set_time_scale`, `runtime set_target_frame_rate`. Кнопка через `button.onClick.Invoke()` идёт между кадрами, а мышь — внутри кадра через `EventSystem`: «не воспроизвелось скриптом» не значит «нет бага». Если `simulate_key` не доходит до `Keyboard.current` — `InputSystem.QueueStateEvent`.
- Multiplayer Play Mode: `editor.playmode list_instances`, затем `--instance <имя>`.

## Снимки экрана
- `capture game_view --max-resolution 960` → base64 в ответе. `--output-path` можно указать вне `Assets/` (без `.meta`). Есть `capture scene_view` и `capture editor_window` (любое окно редактора: инспектор, консоль).
- При редакторе без фокуса кадр бывает устаревшим: перед снимком `UnityEditorInternal.InternalEditorUtility.RepaintAllViews()` + пауза ~0,5 с. Если кадр противоречит логике — сначала проверить состояние.
- Снимки — в пропорциях `Camera.main.aspect` (переключение платформы меняет пропорции Game View).

## Тесты
- В открытом редакторе: `unity command test run --mode editor --filter <сборка> --filter-type assembly --result-only` → JSON. Есть `test list`, `test status`, `test cancel`. Не перекомпилирует — сначала `unity recompile`.
- Утилита `unity test` (`--mode EditMode|PlayMode`, отчёт NUnit/JUnit): `--affected [--since <ref>]` — только тесты, которых касаются изменения; `--rerun-failed`, `--retries N`, `--shard N/M`, `--coverage`. Код 8 — тесты упали, 6 — не скомпилировалось.
- `unity watch test` перезапускает `--affected` при изменении файлов (не в CI).
- «Found 0 test(s)» или `recompile` «упал» без ошибок → проверить `Library/ScriptAssemblies` и `GetLastError` в `Editor.log` (1455 — кончилась подкачка: два редактора + AssetImportWorker'ы). Лечение: закрыть простаивающие AssetImportWorker, затем `CompilationPipeline.RequestScriptCompilation(RequestScriptCompilationOptions.CleanBuildCache)`.

## Сборки и CI
- `unity build` (без `--execute-method`): `--target`, `--profile` (Build Profiles), `--output`, `--list-targets`, `--list-profiles`, `--create-profile <target>`; при открытом редакторе собирает через него. `unity build run` — WebGL на локальном сервере с открытием в браузере. Android — подпись, APK/AAB.
- В редакторе: `build list_profiles`, `build set_profile`, `build.target switch` (+ `switch_status`).
- **`Succeeded` не значит, что сборка свежая.** После сборки сверять время и размер файлов в папке сборки. Ловушки WebGL (Mobile TD): `SwitchActiveBuildTarget` в `EditorApplication.delayCall` не выполняется, пока окно редактора без фокуса — `EditorUserBuildSettings.SwitchActiveBuildTargetAsync`; `build run` после правки ассета может собрать «только скрипты» (`Run script only build`, «player data was not rebuilt») — `--options '["CleanBuildCache","DetailedBuildReport"]'`; звук короче 2049 сэмплов не кодируется в AAC и молча пропадает из сборки (`FSBTool ERROR` в `Editor.log`) — дописать тишину в конец файла.
- `unity ci` — заготовки CI; `unity doctor --ci` — предварительная проверка; `unity cache key` — ключ кэша `Library`. `ProjectSettings/UnityCliConfig.json` — умолчания сборки и тестов и диапазон версий CLI.

## Профилирование
- `diagnostics profiler_targets` → `profiler_connect` → `profiler_record` / `profiler_record_stop` → `profiler_summary`, `profiler_frame`, `profiler_markers`; `diagnostics memory_snapshot`; `diagnostics get_performance`.

## Ассеты, сцены, VCS
- `asset create`, `component set_field` (элемент — `_list.Array.data[i]`, размер — `_list.Array.size`, ссылка — `{"path":"Assets/..."}`), `prefab create / instantiate / apply_overrides`. На диск пишет только `script eval 'UnityEditor.AssetDatabase.SaveAssets();'` (`editor save_all` сохраняет лишь сцены).
- `asset create` не порождает `ObjectChangeEvents` — `play_readiness` его не видит; «разрешено» после своих правок не гарантирует, что редактор их обработал.
- `navmesh bake_surfaces` в 1.0 — заглушка: `Unity.AI.Navigation.Editor.NavMeshAssetManager.instance.StartBakingSurfaces(...)` через `script eval`, затем `scene save`.
- `unity vcs diff`, `unity vcs blame <сцена|префаб>`, `unity vcs summarize --objects --to <ref>` — читаемый разбор изменений сцен и префабов.
- PlayerSettings на диск: `EditorUtility.SetDirty(Unsupported.GetSerializedAssetInterfaceSingleton("PlayerSettings"))` + `SaveAssets` (один `SaveAssets` не сохраняет).
- Редактор закрыт: `unity run --command <[CliCommand]>` (без GUI) или `Unity.exe -batchmode -quit -projectPath <проект> -executeMethod <Класс.Метод> -logFile <scratchpad>`.
- После переключения платформы смотреть `git diff ProjectSettings/` (например, включается `UnityConnectSettings.m_Enabled`).

## Документация
- `unity docs <класс|тема>` — документация под версию редактора проекта; `--content` — Markdown в терминал (удобно читать самому), `--search`, `--package <имя>` — мануал пакета нужной версии, `unity docs cache add --api` — офлайн-кэш.

## Отладка
- После падения Unity смотреть `Editor-prev.log`. Для зависаний — метки времени синхронной записью в файл (`File.AppendAllText`).
- VS не подключается к Unity: проверить `netstat` на порт `56000 + PID % 1000`, затем переключить Debug-режим Unity заново.
