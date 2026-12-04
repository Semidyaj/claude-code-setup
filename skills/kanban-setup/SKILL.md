---
name: kanban-setup
description: Завести и настроить доску GitHub Projects для нового проекта по правилам ~/.claude/github-kanban.md (колонки, разделы, метки, вехи-релизы, id в CLAUDE.md) и выдать пользователю список ручной настройки.
argument-hint: "[название проекта]"
---

# /kanban-setup — доска задач для проекта

Подсказка пользователя (может быть пустой): `$ARGUMENTS`. Отвечать по-русски. Правила ведения доски — `~/.claude/github-kanban.md`, прочитать перед началом. `gh` в bash — `"/c/Program Files/GitHub CLI/gh.exe"`. Владелец досок — `Semidyaj` (не `@me`: с ним `project link` падает).

## 1. Проверки

- Проект — git-репозиторий с remote на GitHub (`git remote -v`). Нет репозитория на GitHub — остановиться и спросить.
- В `CLAUDE.md` проекта уже есть ссылка на `github-kanban.md` → доска уже есть: сказать и закончить.
- `gh auth status` — в scopes есть `project`. Нет → пользователь выполняет `gh auth refresh -s project -h github.com` **в отдельном окне PowerShell** (через `!` в Claude Code вход обрывается по таймауту): копирует код, открывает github.com/login/device, вставляет, Authorize. Серая кнопка Authorize — устаревший код: запустить команду заново (мешать может VPN).

## 2. Согласовать с пользователем (одним сообщением)

- **Название доски** — как проект, по-английски.
- **Вехи-релизы** — предложить по целям проекта (пример игры: `M0 Pre-production`, `M1 <первая площадка> MVP`, `M2 …`, финал `Release`).
- **Разделы (Section)** — для Unity-игры взять список из `github-kanban.md`; для другого типа проекта предложить свой (английские имена, у каждого описание).
- Нужно ли поле **Feature** (если в проекте ведётся `Docs/Features.md` с номерами `F-x.y`).

## 3. Создание (после согласования)

1. `gh project create --owner Semidyaj --title "<Название>" --format json` → номер `<N>` и id `<P>`; `gh project link <N> --owner Semidyaj --repo Semidyaj/<repo>`.
2. **Status:** `gh project field-list <N> --owner Semidyaj --format json` → id поля и вариантов Todo / In Progress / Done. Через GraphQL `updateProjectV2Field` (запрос — файлом в scratchpad, `gh api graphql -F query=@<файл>`) задать варианты Backlog, To approve, Todo, In Progress, Done; у существующих передавать `id` — тогда значения на карточках сохраняются. Цвет (`color`) и описание (`description`) обязательны к передаче.
3. **Section:** `gh project field-create <N> --owner Semidyaj --name Section --data-type SINGLE_SELECT --single-select-options "<A,B,…>"`, затем тем же `updateProjectV2Field` добавить описания и цвета (с `id`).
4. **Feature** (если нужно): `gh project field-create <N> --owner Semidyaj --name Feature --data-type TEXT`.
5. **Метки:** удалить стандартные метки GitHub (`gh label list`; оставить `bug`, `documentation`), создать `feature`, `decision`, `tech` (`gh label create <имя> -c <цвет> -d "<описание>"`).
6. **Вехи:** `gh api -X POST repos/Semidyaj/<repo>/milestones -f title="<веха>"` по списку.
7. **CLAUDE.md проекта** — строка «**Задачи** — доска github.com/users/Semidyaj/projects/<N> «<Название>» (правила — `~/.claude/github-kanban.md`): номер, id доски; id полей Status, Section, Feature. Этапы — вехи-релизы.» Эта ссылка — признак подключения для `/push`, `/merge`, `/handoff`.
8. **Первые карточки** — по текущему плану проекта, если пользователь хочет: issue → `item-add` → Section и Status (автоматизация ставит Backlog при добавлении — свой статус выставлять после неё и проверять).

## 4. Отчёт и ручная настройка

Показать: ссылку на доску, что создано (колонки, разделы, метки, вехи, карточки), где записаны id. Затем — **что пользователь настраивает сам в браузере** (через API это не делается):

1. **Виды** (`+ New view`): Board по Status (есть по умолчанию); Table → Group by **Section**; Table → Group by **Milestone**.
2. **Автоматизации** (меню доски `…` → Workflows), включить и сохранить:
   - Item added to project → Status: Backlog;
   - Item closed → Status: Done;
   - Item reopened → Status: Todo;
   - Auto-close issue (при Status: Done);
   - Auto-add to project → репозиторий проекта, фильтр `is:issue is:open`;
   - Auto-add sub-issues to project — включено по умолчанию, проверить.
   - Pull request linked / merged, Code review — не нужны.
3. По желанию: Auto-archive items для старых Done (`is:closed updated:<@today-30d`).

Ничего не коммитить: правка `CLAUDE.md` остаётся в рабочей копии.
