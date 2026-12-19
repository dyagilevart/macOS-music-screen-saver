# Обложки Яндекс Музыки

Yandex Music screensaver for macOS. Album covers from your Yandex Music favorites fill the screen as a tile grid, and every so often one tile flips to another cover. This is an unofficial project and is not affiliated with Yandex.

Заставка для macOS в духе классической iTunes Album Artwork: обложки альбомов из Любимого Яндекс Музыки. Плитка закрывает весь экран, время от времени одна обложка переворачивается. Проект неофициальный и не связан с Яндексом.

По умолчанию берутся обложки из «Любимого» в приложении «Яндекс Музыка»: лайкнутые треки, альбомы и исполнители. Чарты и чужие подборки не показываются. Можно указать свою папку с картинками.

Заставка читает только локальные файлы. Аккаунт, сеть, cookies, ключи и токены не используются.

![Yandex Music screensaver for macOS: album covers fill the screen as a tile grid](docs/screensaver.jpg)

## Скачать

Готовый бандл лежит в [Releases](https://github.com/dyagilevart/macOS-music-screen-saver/releases/latest). Xcode для установки не нужен. Download `YandexMusic.saver.zip`, unzip it, and open the `.saver` file.

1. Скачайте `YandexMusic.saver.zip` и распакуйте его.
2. Откройте `YandexMusic.saver` и подтвердите установку. Либо скопируйте бандл в `~/Library/Screen Savers/`.
3. Если macOS блокирует запуск, снимите карантин:

```bash
xattr -cr ~/Library/Screen\ Savers/YandexMusic.saver
```

4. Откройте «Любимое» в Яндекс Музыке, затем включите заставку **Обложки Яндекс Музыки**. Подробности ниже.

Нужны Mac на Apple Silicon и macOS 13 или новее.

## Что нужно для сборки

- Mac на Apple Silicon (arm64)
- macOS 13 или новее
- полный Xcode.app, не только Command Line Tools
- приложение «Яндекс Музыка» (`ru.yandex.desktop.music`), если обложки должны браться из кэша

## Как собрать у себя

1. Склонируйте репозиторий и соберите заставку:

```bash
git clone https://github.com/dyagilevart/macOS-music-screen-saver.git
cd macOS-music-screen-saver
./build.sh
```

`./build.sh` вызывает `xcodebuild` из `/Applications/Xcode.app` и не переключает `xcode-select`. То же самое делает `make`. Готовый бандл: `build/YandexMusic.saver`.

Если в связке ключей есть сертификат Apple Development, скрипт подписывает бандл им. Иначе ставится локальная ad-hoc подпись.

2. Установите бандл для текущего пользователя:

```bash
mkdir -p ~/Library/Screen\ Savers
rm -rf ~/Library/Screen\ Savers/YandexMusic.saver
cp -R build/YandexMusic.saver ~/Library/Screen\ Savers/
```

Можно также открыть `build/YandexMusic.saver` и подтвердить установку.

3. Если macOS не даёт запустить только что скопированный бандл, снимите карантин:

```bash
xattr -cr ~/Library/Screen\ Savers/YandexMusic.saver
```

4. Откройте «Любимое» в Яндекс Музыке и полистайте коллекцию, чтобы обложки попали в локальный кэш.

5. Включите заставку:

- macOS 26 и новее: **System Settings → Wallpaper → Screen Saver…**
- macOS 14 и 15: **System Settings → Screen Saver**
- macOS 13: **System Settings → Lock Screen → Screen Saver**

Выберите **Custom**, прокрутите список вниз и нажмите **Обложки Яндекс Музыки**. Кнопка **Options…** открывает выбор папки. Задержку задаёт **Start Screen Saver**.

6. Проверьте сразу:

```bash
open -a ScreenSaverEngine
```

Любая клавиша или движение мыши закрывает предпросмотр.

## Если заставки нет в списке

На свежих macOS список иногда не обновляется сразу после установки.

1. Полностью закройте System Settings.
2. Выполните `killall WallpaperAgent`.
3. Снова откройте настройки заставки и прокрутите список до конца.

Если пункта всё ещё нет, выйдите из учётной записи и войдите снова.

## Параметры

В окне параметров:

- **Папка с обложками** — путь к своей папке, кнопки **Выбрать…** и **Сбросить**.
- Если папка не выбрана, используются обложки из кэша Яндекс Музыки.
- **OK** сохраняет выбор, **Отмена** его отбрасывает.

Своя папка важнее кэша. Подойдут JPEG, PNG, HEIC, WebP, GIF, TIFF и BMP: почти квадратные, сторона не меньше 100 пикселей. Поиск идёт и во вложенные папки.

## Откуда берутся обложки

Яндекс Музыка хранит уже загруженные картинки в кэше Chromium, без расширений файлов. Заставка смотрит только в существующие каталоги и не создаёт их сама:

- `~/Library/Application Support/YandexMusic/Cache/Cache_Data` — основной кэш настольного приложения
- `~/Library/Caches/ru.yandex.desktop.music`
- те же имена в `~/Library/Application Support`, `~/Library/Caches` и `~/Library/Containers`, если каталог есть

Список «Любимого» читается из уже скачанных ответов API в том же кэше. Если коллекцию давно не открывали, откройте её в Яндекс Музыке и запустите заставку снова. Cookies, Local Storage и токены не открываются.

В память попадает до 160 обложек, в окне предпросмотра меньше. Если обложек меньше, чем плиток, часть картинок повторяется.

Если подходящих обложек нет, заставка показывает чёрный фон и короткую надпись, что обложки не найдены и папку можно выбрать в параметрах.

## Удаление

Сначала выберите другую заставку в System Settings, затем удалите бандл:

```bash
rm -rf ~/Library/Screen\ Savers/YandexMusic.saver
```

## Ограничения

- Сборка рассчитана на arm64, цель развёртывания macOS 13.
- JPEG, PNG и HEIC декодирует ImageIO. WebP тоже, если его понимает система. Неподдерживаемый файл пропускается.
- Заставка работает в песочнице системного процесса. Если кэш другого приложения недоступен, выберите свою папку с картинками: доступ запоминается закладкой.
- Если в кэше нет ответа со списком «Любимого», заставка остаётся пустой и не показывает чарт.
- Анимация идёт около 30 кадров в секунду и останавливается в `stopAnimation`. У каждого экрана своя сетка плиток.
- Сторонние `.saver` на новых macOS зависят от системного legacy-режима. Если после обновления системы заставка не запускается, пересоберите её из этого репозитория.

## Лицензия

MIT. См. [LICENSE](LICENSE).
