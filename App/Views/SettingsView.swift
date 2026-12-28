import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var downloadSize: Int64 = 0
    @State private var asksToClear = false

    var body: some View {
        @Bindable var settings = model.settings
        NavigationStack {
            Form {
                Section("التشغيل") {
                    Picker("زر الرجوع", selection: $settings.skipBack) { skipChoices }
                    Picker("زر التقديم", selection: $settings.skipForward) { skipChoices }
                    Picker("السرعة المعتادة", selection: $settings.defaultSpeed) {
                        ForEach([0.75, 1, 1.1, 1.25, 1.5, 1.75, 2], id: \.self) { Text(Format.speed($0)) }
                    }
                    Toggle("تشغيل التالي تلقائيًا", isOn: $settings.playsNext)
                }
                Section {
                    Toggle("رجوع ذكي بعد التوقف", isOn: $settings.smartRewind)
                    Toggle("تعزيز الصوت", isOn: $settings.voiceBoost)
                } footer: {
                    Text("الرجوع الذكي يعيدك من 3 إلى 30 ثانية حسب مدة التوقف. تعزيز الصوت يرفع التسجيلات الخافتة، ولا يعمل مع يوتيوب.")
                }
                Section("مؤقت النوم") {
                    Toggle("خفض الصوت تدريجيًا", isOn: $settings.sleepFade)
                    Toggle("هزّ الهاتف للتمديد 10 دقائق", isOn: $settings.shakeToExtend)
                }
                Section {
                    Picker("Dynamic Island", selection: $settings.island) {
                        ForEach(IslandChoice.allCases, id: \.self) { Text($0.name) }
                    }
                } footer: { Text("على الأجهزة التي بلا Dynamic Island تظهر البطاقة على شاشة القفل.") }
                Section("المظهر") {
                    Picker("المظهر", selection: $settings.appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.name) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                Section("وقت الاستماع") {
                    LabeledContent("اليوم", value: heard(1))
                    LabeledContent("آخر 7 أيام", value: heard(7))
                }
                Section("التخزين") {
                    LabeledContent("الحلقات المحمّلة", value: Format.bytes(downloadSize))
                    if !library.downloads.isEmpty { Button("حذف كل التنزيلات", role: .destructive) { asksToClear = true } }
                }
                Section { LabeledContent("الإصدار", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") }
            }
            .navigationTitle("الإعدادات").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم", systemImage: "checkmark") { dismiss() } } }
            .onChange(of: settings.voiceBoost) { model.applyVoiceBoost() }
            .onChange(of: settings.island) { model.refreshIsland() }
            .task(id: library.downloads.count) { downloadSize = await Task.detached { Folders.size(of: Folders.downloads) }.value }
            .confirmationDialog("حذف كل الحلقات المحمّلة؟", isPresented: $asksToClear, titleVisibility: .visible) {
                Button("حذف", role: .destructive) { library.downloads.forEach { model.downloads.remove($0) } }
            } message: { Text("يبقى تقدّمك محفوظًا، ويمكنك تنزيلها مجددًا.") }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(settings.appearance.scheme)
    }

    private var skipChoices: some View {
        ForEach(AppSettings.skipChoices, id: \.self) { Text("\($0) ثانية") }
    }

    private func heard(_ days: Int) -> String {
        let seconds = library.listened(lastDays: days)
        return seconds < 60 ? "أقل من دقيقة" : Format.length(seconds)
    }
}
