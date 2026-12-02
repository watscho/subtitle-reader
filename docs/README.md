# Документация Subtitle Reader

Чтобы продолжить работу после перерыва, открой [прогресс проекта](progress.md).

| Что нужно узнать | Где смотреть |
| --- | --- |
| Как установить приложение, выбрать голоса и начать чтение | [Руководство пользователя](../README.md) |
| Как настроить профиль, персонажей, личные голоса и фоновую речь | [Игровой режим](game-mode.md) |
| Как сравнивали качество OCR и почему выбран текущий вариант | [Проверка PS Remote Play OCR](remote-play-ocr.md) |
| Сколько проходит от появления субтитра до первого аудиобуфера | [Замеры озвучки в GTA](remote-play-audio.md) |
| Что входит в каждую версию и как сравнивали скорость моделей | [Changelog и замеры голосов](../CHANGELOG.md) |
| Какие этапы и критерии согласованы для OCR и массовой озвучки | [План и результат проверки](superpowers/plans/2026-12-02-remote-play-ocr-character-playback.md) |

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
| Проверить подсчёт ошибок OCR и задержек | `python3 -m unittest discover -s Tests/RemotePlay -p 'test_*.py'` |
| Проверить подготовку реплик для Qwen | `python3 -m unittest discover -s Tests -p 'QwenDeliveryTests.py'` |

Для проверки распознавания на игровых кадрах используй раздел «Воспроизведение» в [отчёте по OCR](remote-play-ocr.md). Там указаны контрольные версии, формат разметки и команды прогона.
