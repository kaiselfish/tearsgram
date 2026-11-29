import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext
import PresentationDataUtils
import SGItemListUI
import SGSimpleSettings

private enum SGBadgeSection: Int32, SGItemListSection {
    case add
    case list
    case shared
}

private enum SGBadgeLink: Hashable {
    case badge(Int64)
}

private enum SGBadgeAction: Hashable {
    case selectPeer
    case add
    case copyJSON
    case openGitHub
    case refresh
}

private typealias SGBadgeEntry = SGItemListUIEntry<SGBadgeSection, String, String, String, SGBadgeLink, SGBadgeAction>

private let badgeColors: [(name: String, nameRu: String, value: String)] = [
    ("Green", "Зелёный", "#34C759"),
    ("Blue", "Синий", "#0A84FF"),
    ("Orange", "Оранжевый", "#FF9F0A"),
    ("Purple", "Фиолетовый", "#AF52DE"),
    ("Red", "Красный", "#FF453A"),
    ("Teal", "Бирюзовый", "#30B0C7")
]

public func sgBadgesController(context: AccountContext) -> ViewController {
    let changed = ValuePromise(true, ignoreRepeated: false)
    var presentImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    var pendingPeerId: Int64?
    var pendingPeerName: String?
    var badgeText = "MOD"
    var badgeColor = badgeColors[0].value
    var badgeColorName = badgeColors[0].name

    let arguments = SGItemListArguments<String, String, String, SGBadgeLink, SGBadgeAction>(context: context, setOneFromManyValue: { setting in
        guard setting == "color" else { return }
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = badgeColors.map { color in
            ActionSheetButtonItem(title: ru ? color.nameRu : color.name, color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                badgeColor = color.value
                badgeColorName = ru ? color.nameRu : color.name
                changed.set(true)
            })
        }
        items.append(ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
            sheet?.dismissAnimated()
        }))
        sheet.setItemGroups([ActionSheetItemGroup(items: items)])
        presentImpl?(sheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
    }, openDisclosureLink: { link in
        switch link {
        case let .badge(id):
            let data = context.sharedContext.currentPresentationData.with { $0 }
            let ru = data.strings.baseLanguageCode.hasPrefix("ru")
            let isLocal = SGCustomBadges.shared.isLocal(id: id)
            let sheet = ActionSheetController(presentationData: data)
            var items: [ActionSheetItem] = []
            items.append(ActionSheetButtonItem(title: ru ? "Скопировать ID" : "Copy ID", color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                UIPasteboard.general.string = String(id)
            }))
            if isLocal {
                items.append(ActionSheetButtonItem(title: ru ? "Удалить бейдж" : "Delete badge", color: .destructive, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    SGCustomBadges.shared.removeLocal(id: id)
                    changed.set(true)
                }))
            }
            items.append(ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
                sheet?.dismissAnimated()
            }))
            sheet.setItemGroups([ActionSheetItemGroup(items: items)])
            presentImpl?(sheet, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
        }
    }, action: { action in
        switch action {
        case .selectPeer:
            let controller = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .excludeDisabled]))
            controller.peerSelected = { [weak controller] peer, _ in
                pendingPeerId = peer.id.id._internalGetInt64Value()
                pendingPeerName = peer.compactDisplayTitle
                controller?.dismiss()
                changed.set(true)
            }
            presentImpl?(controller, ViewControllerPresentationArguments(presentationAnimation: .modalSheet))
        case .add:
            guard let peerId = pendingPeerId else { return }
            let text = badgeText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            SGCustomBadges.shared.setLocal(SGBadge(id: peerId, text: String(text.prefix(16)), color: badgeColor))
            changed.set(true)
        case .copyJSON:
            UIPasteboard.general.string = SGCustomBadges.shared.exportJSON()
            let data = context.sharedContext.currentPresentationData.with { $0 }
            let ru = data.strings.baseLanguageCode.hasPrefix("ru")
            presentImpl?(textAlertController(context: context, title: ru ? "JSON скопирован" : "JSON copied", text: ru ? "Вставьте его в branding/badges.json в репозитории tearsgram, чтобы бейджи увидели все пользователи клиента." : "Paste it into branding/badges.json in the tearsgram repository so every client user sees the badges.", actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]), nil)
        case .openGitHub:
            if let url = URL(string: "https://github.com/kaiselfish/tearsgram/edit/master/branding/badges.json") {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        case .refresh:
            SGCustomBadges.shared.syncIfNeeded(force: true, completion: { _ in
                DispatchQueue.main.async {
                    changed.set(true)
                }
            })
        }
    }, searchInput: { text in
        badgeText = String(text.prefix(16))
        changed.set(true)
    })

    SGCustomBadges.shared.syncIfNeeded(completion: { _ in
        DispatchQueue.main.async {
            changed.set(true)
        }
    })

    let signal = combineLatest(context.sharedContext.presentationData, changed.get())
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        let counter = SGItemListCounter()
        var entries: [SGBadgeEntry] = []

        entries.append(.header(id: counter.count, section: .add, text: ru ? "Выдать бейдж" : "Grant a badge", badge: nil))
        entries.append(.action(id: counter.count, section: .add, actionType: .selectPeer, text: pendingPeerName.map { (ru ? "Аккаунт: " : "Account: ") + $0 } ?? (ru ? "Выбрать аккаунт" : "Choose account"), kind: .generic))
        entries.append(.searchInput(id: counter.count, section: .add, title: NSAttributedString(string: ru ? "Текст: " : "Text: ", font: Font.regular(ItemListPresentationData(data).fontSize.itemListBaseFontSize), textColor: data.theme.list.itemPrimaryTextColor), text: badgeText, placeholder: "MOD"))
        entries.append(.oneFromManySelector(id: counter.count, section: .add, settingName: "color", text: ru ? "Цвет" : "Color", value: badgeColorName, enabled: true))
        let canAdd = pendingPeerId != nil && !badgeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        entries.append(.action(id: counter.count, section: .add, actionType: .add, text: ru ? "Добавить бейдж" : "Add badge", kind: canAdd ? .generic : .disabled))
        entries.append(.notice(id: counter.count, section: .add, text: ru ? "Локальный бейдж сразу виден рядом с ником на этом устройстве. Чтобы его видели все пользователи tearsgram, добавьте его JSON в общий список ниже." : "A local badge appears next to the name on this device immediately. To show it to every tearsgram user, add its JSON to the shared list below."))

        let badges = SGCustomBadges.shared.allBadges
        entries.append(.header(id: counter.count, section: .list, text: ru ? "Бейджи (\(badges.count))" : "Badges (\(badges.count))", badge: nil))
        if badges.isEmpty {
            entries.append(.notice(id: counter.count, section: .list, text: ru ? "Пока нет ни одного бейджа." : "There are no badges yet."))
        } else {
            for badge in badges {
                let local = SGCustomBadges.shared.isLocal(id: badge.id)
                let suffix = local ? (ru ? " · локальный" : " · local") : ""
                entries.append(.disclosure(id: counter.count, section: .list, link: .badge(badge.id), text: "\(badge.text)  ·  ID \(badge.id)\(suffix)"))
            }
        }

        entries.append(.header(id: counter.count, section: .shared, text: ru ? "Общий список" : "Shared list", badge: nil))
        entries.append(.notice(id: counter.count, section: .shared, text: ru ? "Список хранится в branding/badges.json репозитория tearsgram и загружается всеми клиентами. Формат: {\"badges\":[{\"id\":123456789,\"text\":\"MOD\",\"color\":\"#34C759\"}]}. Изменения в приложении локальные; для общего бейджа опубликуйте JSON в репозитории." : "The list lives in branding/badges.json in the tearsgram repository and is loaded by every client. Format: {\"badges\":[{\"id\":123456789,\"text\":\"MOD\",\"color\":\"#34C759\"}]}. Changes in the app are local; publish the JSON in the repository to share a badge."))
        entries.append(.action(id: counter.count, section: .shared, actionType: .copyJSON, text: ru ? "Скопировать JSON" : "Copy JSON", kind: .generic))
        entries.append(.action(id: counter.count, section: .shared, actionType: .openGitHub, text: ru ? "Открыть файл на GitHub" : "Open the file on GitHub", kind: .generic))
        entries.append(.action(id: counter.count, section: .shared, actionType: .refresh, text: ru ? "Обновить общий список" : "Refresh the shared list", kind: .generic))

        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(ru ? "Бейджи" : "Badges"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, ensureVisibleItemTag: nil)
        return (state, (list, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    presentImpl = { [weak controller] next, arguments in
        controller?.present(next, in: .window(.root), with: arguments)
    }
    return controller
}
