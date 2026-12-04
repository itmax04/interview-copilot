import AppKit
import CopilotCore
import SwiftUI

/// Settings → Hotkeys, строка «Клавиша ответа» (COPILOT-26 R-08): правый ⌥ / F-клавиша / выкл., состояние разрешения
/// «Мониторинг ввода» и кнопка «Открыть настройки». Приложение разрешение только читает и открывает нужный раздел
/// Системных настроек; включает его владелец вручную.
struct AnswerKeySettingsSection: View {
    @Bindable var model: AppModel
    /// Для снимков интерфейса: подменяет состояние разрешения.
    var accessOverride: AnswerKeyMonitor.Access?
    /// Причина, по которой F-клавиша не зарегистрирована (занята другим приложением), review P-09 F5.
    var functionKeyFailure: String?
    @State private var access = AnswerKeyMonitor.access
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var currentAccess: AnswerKeyMonitor.Access { accessOverride ?? access }

    var body: some View {
        Section {
            HStack {
                Text("Клавиша ответа")
                Spacer()
                Picker("Клавиша ответа", selection: $model.settings.answerKeyChoice) {
                    Text("Правый ⌥").tag(AnswerKeyChoice.rightOption)
                    Text("F-клавиша").tag(AnswerKeyChoice.functionKey)
                    Text("Выкл.").tag(AnswerKeyChoice.off)
                }
                .labelsHidden()
                .fixedSize()
            }
            if model.settings.answerKeyChoice == .functionKey {
                Picker("F-клавиша", selection: $model.settings.answerFunctionKeyCode) {
                    ForEach(HotkeyBinding.answerFunctionKeyOptions, id: \.self) { code in
                        Text(verbatim: HotkeyBinding(keyCode: code, modifiers: 0).displayString).tag(code)
                    }
                }
                .fixedSize()
            }
            statusLine
            Text(helpText).font(.footnote).foregroundStyle(.secondary)
        }
        .onReceive(timer) { _ in access = AnswerKeyMonitor.access }
    }

    @ViewBuilder private var statusLine: some View {
        if model.settings.answerKeyChoice == .functionKey, let functionKeyFailure {
            Label(functionKeyFailure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
        }
        if model.settings.answerKeyChoice == .rightOption {
            if currentAccess == .granted {
                Label("Правый ⌥ — разрешение «Мониторинг ввода» выдано", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).font(.callout)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Правый ⌥ — нужно разрешение «Мониторинг ввода»", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).font(.callout)
                    HStack {
                        Button("Открыть настройки") { NSWorkspace.shared.open(Permissions.inputMonitoringSettingsURL) }
                        Text("Без разрешения работают кнопка «Ответить» и ⌃⌥↩.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var helpText: String {
        switch model.settings.answerKeyChoice {
        case .rightOption:
            L("Одиночное нажатие правого ⌥ отвечает на то, что собеседник уже сказал. Разрешение включает владелец в Системных настройках; после включения приложение может попросить перезапуск.")
        case .functionKey:
            L("F-клавиша работает из любого окна без дополнительных разрешений; на MacBook может понадобиться fn. Занятую клавишу выберите другую.")
        case .off:
            L("Клавиша выключена: отвечайте кнопкой «Ответить» или ⌃⌥↩.")
        }
    }
}
