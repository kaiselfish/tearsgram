import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext
import SGItemListUI
import SGSimpleSettings
import SGProUI
import SettingsUI
import UserNotifications

private enum SGModSection: Int32, SGItemListSection {
    case appearance
    case pseudoPro
    case privacy
    case deleted
    case camera
    case voice
    case notifications
}

private enum SGModToggle: Hashable {
    case pseudoPro, ghost, deleted, unlimitedArchive, background, video60, online, afterSend, typing, recording, uploads, reads, stories, interactions
    case localNotifications, backgroundKeepAlive
    case keepViewOnce
    case ignoreCopyProtection
    case allowProtectedScreenshots
}

private enum SGModLink: Hashable {
    case archive
    case pseudoPro
    case icons
    case appBadge
    case badges
}

private typealias SGModEntry = SGItemListUIEntry<SGModSection, SGModToggle, String, String, SGModLink, String>

public func sgModSettingsController(context: AccountContext) -> ViewController {
    let changed = ValuePromise(true, ignoreRepeated: false)
    var pushImpl: ((ViewController) -> Void)?
    var presentImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    var archiveLimitInput = String(SGPrivacySettings.deletedMessagesLimit)
    let arguments = SGItemListArguments<SGModToggle, String, String, SGModLink, String>(context: context, setBoolValue: { setting, value in
        switch setting {
        case .pseudoPro:
            SGPrivacySettings.swiftpseudoPro = value
        case .ghost:
            SGPrivacySettings.ghostMode = value
        case .online:
            SGPrivacySettings.ghostHideOnline = value
        case .afterSend:
            SGPrivacySettings.ghostHideOnlineAfterSend = value
        case .typing:
            SGPrivacySettings.ghostHideTyping = value
        case .recording:
            SGPrivacySettings.ghostHideRecording = value
        case .uploads:
            SGPrivacySettings.ghostHideUploads = value
        case .reads:
            SGPrivacySettings.ghostHideReadReceipts = value
        case .stories:
            SGPrivacySettings.ghostHideStories = value
        case .interactions:
            SGPrivacySettings.ghostHideInteractions = value
        case .background:
            SGPrivacySettings.backgroundDeletedMessages = value
        case .unlimitedArchive:
            SGPrivacySettings.unlimitedDeletedMessages = value
            if !value {
                let _ = sgTrimDeletedMessages(postbox: context.account.postbox).startStandalone()
            }
        case .video60:
            SGPrivacySettings.videoNotes60FPS = value
        case .localNotifications:
            SGPrivacySettings.localNotifications = value
        case .backgroundKeepAlive:
            SGPrivacySettings.backgroundKeepAlive = value
        case .deleted:
            SGPrivacySettings.keepDeletedMessages = value
            if !value {
                // Remove only locally retained, server-deleted rows from this account.
                let _ = sgRemoveRetainedMessages(postbox: context.account.postbox).start()
            }
        case .keepViewOnce:
            SGPrivacySettings.keepViewOnceMedia = value
        case .ignoreCopyProtection:
            SGPrivacySettings.ignoreCopyProtection = value
        case .allowProtectedScreenshots:
            SGPrivacySettings.allowProtectedScreenshots = value
        }
        changed.set(true)
    }, setOneFromManyValue: { setting in
        if setting == "quietHours" {
            let data = context.sharedContext.currentPresentationData.with { $0 }
            let ru = data.strings.baseLanguageCode.hasPrefix("ru")
            let sheet = ActionSheetController(presentationData: data)
            let options: [(value: String, title: String)] = [
                (value: "off", title: ru ? "Выкл" : "Off"),
                (value: "23-8", title: "23:00 - 08:00"),
                (value: "22-7", title: "22:00 - 07:00"),
                (value: "0-7", title: "00:00 - 07:00"),
                (value: "1-9", title: "01:00 - 09:00")
            ]
            var items: [ActionSheetItem] = options.map { option in
                ActionSheetButtonItem(title: option.title, color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    SGPrivacySettings.quietHours = option.value
                    changed.set(true)
                })
            }
            items.append(ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
                sheet?.dismissAnimated()
            }))
            sheet.setItemGroups([ActionSheetItemGroup(items: items)])
            presentImpl?(sheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
            return
        }
        guard setting == "voiceEffect" else { return }
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        let items: [ActionSheetItem] = SGVoiceEffect.allCases.map { effect in
            ActionSheetButtonItem(title: effect.title(russian: ru), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                SGPrivacySettings.voiceEffect = effect
                changed.set(true)
            })
        }
        sheet.setItemGroups([ActionSheetItemGroup(items: items), ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
                sheet?.dismissAnimated()
            })
        ])])
        presentImpl?(sheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    }, openDisclosureLink: { link in
        switch link {
        case .archive:
            pushImpl?(sgDeletedMessagesController(context: context))
        case .pseudoPro:
            guard SGPrivacySettings.swiftpseudoPro else { return }
            pushImpl?(context.sharedContext.makeSGProController(context: context))
        case .icons:
            pushImpl?(themeSettingsController(context: context, focusOnItemTag: .icon))
        case .appBadge:
            if #available(iOS 14.0, *) {
                pushImpl?(sgAppBadgeSettingsController(context: context))
            }
        case .badges:
            pushImpl?(sgBadgesController(context: context))
        }
    }, action: { action in
        if action == "testNotification" {
            let data = context.sharedContext.currentPresentationData.with { $0 }
            let ru = data.strings.baseLanguageCode.hasPrefix("ru")
            let now = Date()
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss"
            let content = UNMutableNotificationContent()
            content.title = "tearsgram"
            content.body = (ru ? "Проверка уведомлений в " : "Notification test at ") + formatter.string(from: now)
            content.sound = .default
            let identifier = "sg.test.\(Int(now.timeIntervalSince1970))"
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5.0, repeats: false))
            UNUserNotificationCenter.current().add(request, withCompletionHandler: { _ in
            })
            return
        }
        if action == "saveArchiveLimit", let limit = Int(archiveLimitInput), (1 ... 10000).contains(limit) {
            SGPrivacySettings.deletedMessagesLimit = limit
            archiveLimitInput = String(limit)
            let _ = sgTrimDeletedMessages(postbox: context.account.postbox).startStandalone()
            changed.set(true)
        }
    }, searchInput: { text in
        // Edit a draft. Never trim while typing "1000" through "1", "10", etc.
        archiveLimitInput = String(text.prefix(6))
        changed.set(true)
    })
    let signal = combineLatest(context.sharedContext.presentationData, changed.get())
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let counter = SGItemListCounter()
        var entries: [SGModEntry] = []
        entries.append(.header(id: counter.count, section: .appearance, text: ru ? "Оформление" : "Appearance", badge: nil))
        entries.append(.disclosure(id: counter.count, section: .appearance, link: .icons, text: ru ? "Иконка приложения" : "App icon"))
        if #available(iOS 14.0, *) {
            entries.append(.disclosure(id: counter.count, section: .appearance, link: .appBadge, text: ru ? "Значок приложения" : "App badge"))
        }
        entries.append(.disclosure(id: counter.count, section: .appearance, link: .badges, text: ru ? "Бейджи аккаунтов" : "Account badges"))
        entries.append(.header(id: counter.count, section: .pseudoPro, text: "Swiftpseudo-Pro", badge: nil))
        entries.append(.toggle(id: counter.count, section: .pseudoPro, settingName: .pseudoPro, value: SGPrivacySettings.swiftpseudoPro, text: "Swiftpseudo-Pro", enabled: true))
        if SGPrivacySettings.swiftpseudoPro {
            entries.append(.disclosure(id: counter.count, section: .pseudoPro, link: .pseudoPro, text: ru ? "Настройки Swiftpseudo-Pro" : "Swiftpseudo-Pro settings"))
        }
        entries.append(.notice(id: counter.count, section: .pseudoPro, text: ru ? "Открывает локальные функции клиента: фильтр сообщений, панель форматирования, резервные копии сеансов и оформление. Настоящую подписку Swiftgram Pro или Telegram Premium не оформляет. После изменения заново откройте чат для обновления панели." : "Enables local client features: message filtering, formatting toolbar, session backups and appearance. Does not purchase Swiftgram Pro or Telegram Premium. Reopen the chat after switching to refresh its toolbar."))
        entries.append(.header(id: counter.count, section: .privacy, text: ru ? "Приватность" : "Privacy", badge: nil))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .ghost, value: SGPrivacySettings.ghostMode, text: ru ? "Режим призрака" : "Ghost mode", enabled: true))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .online, value: SGPrivacySettings.ghostHideOnline, text: ru ? "Скрывать онлайн" : "Hide online status", enabled: true))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .afterSend, value: SGPrivacySettings.ghostHideOnlineAfterSend, text: ru ? "Переходить в офлайн после отправки" : "Request offline after sending", enabled: true))
        entries.append(.notice(id: counter.count, section: .privacy, text: ru ? "После отправки текста, файла или альбома клиент повторно запрашивает офлайн. Сервер Telegram всё равно может кратковременно показывать онлайн получателю; полной невидимости при отправке нет." : "After a text, file or album is sent, requests offline again. Telegram may still briefly show you online to the recipient; sending cannot be completely invisible."))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .typing, value: SGPrivacySettings.ghostHideTyping, text: ru ? "Скрывать набор текста" : "Hide typing", enabled: true))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .recording, value: SGPrivacySettings.ghostHideRecording, text: ru ? "Скрывать запись голоса и кружков" : "Hide voice and video recording", enabled: true))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .uploads, value: SGPrivacySettings.ghostHideUploads, text: ru ? "Скрывать загрузку файлов и медиа" : "Hide file and media upload indicators", enabled: true))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .reads, value: SGPrivacySettings.ghostHideReadReceipts, text: ru ? "Скрывать прочтение сообщений" : "Hide message read receipts", enabled: true))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .stories, value: SGPrivacySettings.ghostHideStories, text: ru ? "Скрывать просмотр историй" : "Hide story views", enabled: true))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .interactions, value: SGPrivacySettings.ghostHideInteractions, text: ru ? "Скрывать выбор стикеров и другие индикаторы" : "Hide sticker and interaction indicators", enabled: true))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .ignoreCopyProtection, value: SGPrivacySettings.ignoreCopyProtection, text: ru ? "Сохранять и пересылать защищённые медиа" : "Save and forward protected media", enabled: true))
        entries.append(.notice(id: counter.count, section: .privacy, text: ru ? "Игнорирует запрет копирования, который автор чата или канала включил для своих сообщений: медиа из таких чатов можно открывать, сохранять в галерею и пересылать. Сохранение выполняется на устройстве и работает всегда. Пересылка зависит ещё и от сервера: если канал запрещает пересылку на своей стороне, сервер может отклонить её." : "Ignores the copy ban that a chat or channel owner sets for their messages: media from such chats can be opened, saved to the photo library and forwarded. Saving happens on the device and always works. Forwarding also depends on the server: if the channel enforces the ban on its side, the server may reject it."))
        entries.append(.toggle(id: counter.count, section: .privacy, settingName: .allowProtectedScreenshots, value: SGPrivacySettings.allowProtectedScreenshots, text: ru ? "Скриншоты и запись экрана" : "Screenshots and screen recording", enabled: true))
        entries.append(.notice(id: counter.count, section: .privacy, text: ru ? "Убирает чёрный экран при скриншотах и записи экрана в чатах с защитой контента и в одноразовых сообщениях. Клиент также не отправляет служебное сообщение о скриншоте. После выключения защиты может понадобиться перезапуск приложения." : "Removes the black screen when taking screenshots or recording the screen in copy-protected chats and one-time messages. The client also stops posting the screenshot service message. Turning protection back on may require an app restart."))

        entries.append(.notice(id: counter.count, section: .privacy, text: ru ? "Выберите скрываемые индикаторы. Главный переключатель сохраняет этот выбор. Отправленное сообщение или файл остаётся видимым получателю; уже отправленные отметки отменить нельзя." : "Choose which activity indicators to hide. The master switch preserves your selections. Sent messages and files remain visible to the recipient; already sent receipts cannot be undone."))
        entries.append(.toggle(id: counter.count, section: .deleted, settingName: .deleted, value: SGPrivacySettings.keepDeletedMessages, text: ru ? "Удалённые сообщения" : "Deleted messages", enabled: true))
        entries.append(.toggle(id: counter.count, section: .deleted, settingName: .background, value: SGPrivacySettings.backgroundDeletedMessages, text: ru ? "Обрабатывать удалёнки в фоне" : "Process deletions in background", enabled: SGPrivacySettings.keepDeletedMessages))
        entries.append(.notice(id: counter.count, section: .deleted, text: ru ? "Обработка продолжается в отведённое iOS фоновое время и при пробуждении push-уведомлением. При возврате обновления синхронизируются. После принудительного закрытия постоянное сканирование недоступно; сообщения, не полученные этим клиентом, восстановить нельзя." : "Processes updates during iOS background time and push wakeups, then synchronizes on return. Continuous scanning after force-quitting is unavailable; messages never received by this client cannot be recovered."))
        entries.append(.disclosure(id: counter.count, section: .deleted, link: .archive, text: ru ? "Архив удалённых сообщений" : "Deleted message archive"))
        entries.append(.searchInput(id: counter.count, section: .deleted, title: NSAttributedString(string: ru ? "Лимит архива: " : "Archive limit: ", font: Font.regular(ItemListPresentationData(data).fontSize.itemListBaseFontSize), textColor: data.theme.list.itemPrimaryTextColor), text: archiveLimitInput, placeholder: "200"))
        let validArchiveLimit = Int(archiveLimitInput).map { (1 ... 10000).contains($0) } ?? false
        entries.append(.action(id: counter.count, section: .deleted, actionType: "saveArchiveLimit", text: ru ? "Сохранить лимит архива" : "Save archive limit", kind: validArchiveLimit ? .generic : .disabled))
        entries.append(.toggle(id: counter.count, section: .deleted, settingName: .unlimitedArchive, value: SGPrivacySettings.unlimitedDeletedMessages, text: ru ? "Бесконечный архив" : "Unlimited archive", enabled: true))
        let archiveLimitDescription = SGPrivacySettings.unlimitedDeletedMessages ? (ru ? "без ограничений по количеству" : "no entry count limit") : (ru ? "до \(SGPrivacySettings.deletedMessagesLimit) записей" : "up to \(SGPrivacySettings.deletedMessagesLimit) entries")
        entries.append(.notice(id: counter.count, section: .deleted, text: ru ? "Введите целое число от 1 до 10000 и нажмите «Сохранить». Сохранённый лимит: \(SGPrivacySettings.deletedMessagesLimit). Бесконечный архив игнорирует этот лимит. При его выключении старейшие записи сверх лимита удаляются из архива и чатов. Размер архива ограничен свободным местом на устройстве." : "Enter an integer from 1 to 10000, then tap Save. Saved limit: \(SGPrivacySettings.deletedMessagesLimit). Unlimited archive ignores this limit. Turning it off removes the oldest entries above the saved limit from the archive and chats. Archive size depends on available device storage."))
        entries.append(.notice(id: counter.count, section: .deleted, text: ru ? "Удалённые сообщения остаются в чате с прозрачностью 50%: \(archiveLimitDescription), включая обычное автоудаление в облачных чатах. Сохраняются текст и ссылки на обычные медиа; не загруженные файлы могут быть недоступны. Секретные чаты, одноразовые и самоуничтожающиеся медиа исключены. Выключение убирает сохранённые сообщения из чата; архив очищается отдельно." : "Deleted messages remain at 50% opacity: \(archiveLimitDescription), including ordinary cloud-chat auto-delete. Keeps text and ordinary media references; files not downloaded may be unavailable. Secret chats, view-once and self-destructing media are excluded. Switching off removes retained chat messages; clear the archive separately."))
        entries.append(.toggle(id: counter.count, section: .deleted, settingName: .keepViewOnce, value: SGPrivacySettings.keepViewOnceMedia, text: ru ? "Одноразовые фото и видео" : "Keep one-time photos and videos", enabled: true))
        entries.append(.notice(id: counter.count, section: .deleted, text: ru ? "После просмотра одноразовое фото или видео остаётся в чате как обычное вложение: его можно открыть снова, переслать или сохранить. Отметка о просмотре всё равно уходит отправителю. Работает для входящих в облачных чатах; секретные чаты не затрагиваются." : "After viewing, a one-time photo or video stays in the chat as an ordinary attachment: it can be opened again, forwarded or saved. The read receipt is still sent to the sender. Works for incoming media in cloud chats; secret chats are not affected."))
        entries.append(.header(id: counter.count, section: .notifications, text: ru ? "Уведомления" : "Notifications", badge: nil))
        entries.append(.toggle(id: counter.count, section: .notifications, settingName: .localNotifications, value: SGPrivacySettings.localNotifications, text: ru ? "Локальные уведомления" : "Local notifications", enabled: true))
        entries.append(.toggle(id: counter.count, section: .notifications, settingName: .backgroundKeepAlive, value: SGPrivacySettings.backgroundKeepAlive, text: ru ? "Не засыпать в фоне" : "Stay awake in background", enabled: SGPrivacySettings.localNotifications))
        entries.append(.notice(id: counter.count, section: .notifications, text: ru ? "Пуш-уведомления от серверов Telegram в этой сборке недоступны: переподписанная подпись не даёт доступ к APNs, а bundle id com.tearsgram.app не совпадает с темой пушей Telegram. Поэтому уведомления показывает сам клиент, пока остаётся запущенным. С включённым «Не засыпать в фоне» он держит соединение и тихо играет беззвучную дорожку (расход батареи выше). После принудительного закрытия из свайпа уведомления не приходят до следующего запуска." : "Push from Telegram servers cannot work in this build: a re-signed profile has no APNs access, and com.tearsgram.app does not match the push topic of Telegram. The client therefore posts its own notifications while it stays running. With Stay awake in background enabled it keeps the connection and plays a silent track (higher battery use). After a swipe-up force quit no notifications arrive until the next launch."))
        entries.append(.oneFromManySelector(id: counter.count, section: .notifications, settingName: "quietHours", text: ru ? "Тихие часы" : "Quiet hours", value: SGPrivacySettings.quietHoursLabel(russian: ru), enabled: SGPrivacySettings.localNotifications))
        entries.append(.action(id: counter.count, section: .notifications, actionType: "testNotification", text: ru ? "Проверить уведомление" : "Send a test notification", kind: .generic))
        entries.append(.notice(id: counter.count, section: .notifications, text: ru ? "Тихие часы: пока окно открыто, баннеры не показываются, но сообщения считаются. Когда окно закрывается, приходит одна сводка: сколько сообщений пришло и в скольких чатах. Если открыть приложение раньше, сводка не появится. «Проверить уведомление» пришлёт тестовый баннер через 5 секунд: нажми кнопку и сверни приложение." : "Quiet hours: while the window is open no banners are posted, but messages are counted. When the window closes one summary arrives with the number of messages and chats. Opening the app first drops the summary. Send a test notification posts a banner in 5 seconds: tap the button, then send the app to the background."))
        entries.append(.toggle(id: counter.count, section: .camera, settingName: .video60, value: SGPrivacySettings.videoNotes60FPS, text: ru ? "Кружки: 60 FPS" : "Video messages: 60 FPS", enabled: true))
        entries.append(.notice(id: counter.count, section: .camera, text: ru ? "Выключено — стандартные 30 FPS. В режиме 60 FPS используется одна камера: фронтальная или задняя, с переключением при записи. Камера должна поддерживать формат 60 FPS. Изменение применяется при следующем открытии записи кружка." : "Off uses the default 30 FPS. 60 FPS uses one camera at a time, front or back, with switching while recording. A supported 60 FPS camera format is required. Changes apply the next time video-message recording opens."))
        entries.append(.header(id: counter.count, section: .voice, text: ru ? "Голосовые сообщения" : "Voice messages", badge: nil))
        entries.append(.oneFromManySelector(id: counter.count, section: .voice, settingName: "voiceEffect", text: ru ? "Войсченджер" : "Voice changer", value: SGPrivacySettings.voiceEffect.title(russian: ru), enabled: true))
        entries.append(.notice(id: counter.count, section: .voice, text: ru ? "Эффект применяется к новым голосовым сообщениям и слышен в предпрослушивании перед отправкой. «Женский голос» повышает тон и осветляет тембр; результат зависит от исходного голоса. Выберите «Без эффекта», чтобы выключить. Уже записанные фрагменты, кружки и звонки не меняются." : "Applies to new voice recordings and is audible in the preview before sending. Female voice raises pitch and brightens the tone; the result depends on your original voice. Select Off to disable. Existing recorded segments, video messages and calls are unchanged."))
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text("tearsgram"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, ensureVisibleItemTag: nil), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] next in
        (controller?.navigationController as? NavigationController)?.pushViewController(next)
    }
    presentImpl = { [weak controller] next, arguments in
        controller?.present(next, in: .window(.root), with: arguments)
    }
    return controller
}
