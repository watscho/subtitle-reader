# Документация Subtitle Reader

Чтобы продолжить работу после перерыва, открой [прогресс проекта](progress.md).

| Что нужно узнать | Где смотреть |
| --- | --- |
| Как установить приложение, выбрать голоса и начать чтение | [Руководство пользователя](../README.md) |
| Как настроить профиль, персонажей, личные голоса и фоновую речь | [Игровой режим](game-mode.md) |
| Как сравнивали качество OCR и почему выбран текущий вариант | [Проверка PS Remote Play OCR](remote-play-ocr.md) |
| Что проверили для L2, дублей, очереди и дикции | [Разговор с NPC и сравнение голосов](npc-dialogue-audio.md) |
| Как проверяли более ранние эпизоды и варианты рамок | [Игровые сцены и контрольные замеры](research/gta-vi-game-optimization-ru.md) |
| Сколько проходит от появления субтитра до первого аудиобуфера | [Замеры озвучки в GTA](remote-play-audio.md) |
| Что входит в каждую версию и как сравнивали скорость моделей | [Changelog и замеры голосов](../CHANGELOG.md) |
| Какие этапы и критерии согласованы для OCR и массовой озвучки | [План и результат проверки](superpowers/plans/2026-12-02-remote-play-ocr-character-playback.md) |

[Библиотека игрового профиля, импорт TSV, перенос и проверка на игровых кадрах](dialogue-library.md)

## Где искать реализацию

- **Захват и OCR.** [SubtitleCapture.swift](../Sources/SubtitleCapture.swift) обрабатывает кадры и запускает Vision. [RemotePlayFrames.swift](../Sources/RemotePlayFrames.swift) содержит обработку кадров Remote Play. [SubtitleGate.swift](../Sources/SubtitleGate.swift) отвечает за подтверждение текста.
- **Профили и персонажи.** [GameProfiles.swift](../Sources/GameProfiles.swift) хранит настройки игр. [CharacterLibrary.swift](../Sources/CharacterLibrary.swift) отвечает за имена, псевдонимы и назначения. Список и массовые действия находятся в [CharacterSettingsView.swift](../Sources/CharacterSettingsView.swift).
- **Очередь и звук.** [SubtitleReader.swift](../Sources/SubtitleReader.swift) связывает захват, профиль и озвучку. [SubtitleQueue.swift](../Sources/SubtitleQueue.swift) управляет очередью, а [SubtitleVoice.swift](../Sources/SubtitleVoice.swift) воспроизводит речь. Локальные модели обслуживают [процессы синтеза](../Voice/).

## Сборка и проверки

Команды выполняются из корня проекта на Mac с Apple Silicon и Xcode Command Line Tools.

| Задача | Команда или инструкция |
| --- | --- |
| Собрать приложение для локальной проверки | `./build.sh` → `build/Subtitle Reader.app` |
| Собрать образ для установки | `./package.sh` → `build/Subtitle Reader.dmg` |
| Узнать номер сборки приложения | `plutil -extract CFBundleVersion raw -o - "build/Subtitle Reader.app/Contents/Info.plist"` |
| Проверить назначение озвучки и сохранение профиля | `bash Tests/Integration/check-character-playback.sh` |
| Собрать контрольный OCR и текущий OCR | `bash Tests/RemotePlay/build-replay.sh "$(mktemp -d)" v1.4.0` |
| Проверить подсчёт ошибок OCR и задержек | `python3 -m unittest discover -s Tests/RemotePlay -p 'test_*.py'` |
| Проверить подготовку реплик для Qwen | `python3 -m unittest discover -s Tests -p 'QwenDeliveryTests.py'` |

Для проверки распознавания на игровых кадрах используй раздел «Воспроизведение» в [отчёте по OCR](remote-play-ocr.md). Там указаны контрольные версии, формат разметки и команды прогона.


### Проверки версии 1.5.0 (39)

- Собрали `ReaderCore` с `-enable-testing` и запустили 17 отдельных Swift-наборов из `Tests/*Tests.swift`. Они покрывают подтверждение субтитров, очередь, сохранённый захват, маршрутизацию, миграцию профилей, экспорт и голоса. Для запуска отдельного набора добавьте в его тестовую копию `@testable import ReaderCore` и соберите её с теми же флагами, что использует [проверка массовой настройки](../Tests/Integration/check-character-playback.sh).
- С тем же модулем запустили `CharacterPlayback.swift` и `WindowSelection.swift` из `Tests/Integration`. Проверили сохранение массовой настройки и предпросмотр рамки L2 на русском и английском, включая справку, жесты, Enter и Escape.
- Запустили 22 теста подготовки реплик для Qwen и три теста оценки OCR и аудио. Сценарии с реальными моделями, разметкой и таймкодами описаны в отчётах [по захвату](remote-play-audio.md) и [по диалогу с NPC](npc-dialogue-audio.md).
- Повторно прогнали Apple Vision на 100 кадрах сцены 00:24–00:44 из записи 2 декабря. Текущий OCR подтвердил все 11 реплик. Текст, имена и порядок совпали с журналом контроля 1.4.0. [Сцена и команда извлечения](remote-play-audio.md#телефонный-разговор-и-прохожие-2-декабря-2026)
- Собрали локальный DMG через `package.sh`. Проверили `hdiutil verify`, подпись смонтированного приложения через `codesign --verify --deep --strict` и версию 1.5.0 (39) из его `Info.plist`. В упакованном VoxCPM2 повторили две реплики Туристки. PCM побайтно совпал с проверенными образцами сборки 38.
