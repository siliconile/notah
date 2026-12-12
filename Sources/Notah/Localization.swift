import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable {
    case arabic = "ar"
    case english = "en"

    var isRTL: Bool { self == .arabic }
    var layoutDirection: LayoutDirection { isRTL ? .rightToLeft : .leftToRight }
    var displayName: String { self == .arabic ? "العربية" : "English" }
    var switchLabel: String { self == .arabic ? "English" : "العربية" }
}

final class L10n: ObservableObject {
    static let shared = L10n()
    private static let key = "notahAppLanguage"

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.key)
        }
    }

    private init() {
        if let saved = UserDefaults.standard.string(forKey: Self.key),
           let parsed = AppLanguage(rawValue: saved) {
            language = parsed
        } else {
            language = .arabic
        }
    }

    var isArabic: Bool { language == .arabic }
    var layoutDirection: LayoutDirection { language.layoutDirection }

    func toggle() {
        language = isArabic ? .english : .arabic
    }

    // Navigation & Scope
    var allNotes: String { isArabic ? "كل الملاحظات" : "All Notes" }
    var inbox: String { isArabic ? "الوارد" : "Inbox" }
    var folders: String { isArabic ? "المجلدات" : "Folders" }
    var vault: String { isArabic ? "الخزنة" : "Vault" }
    var backToNotes: String { isArabic ? "العودة للملاحظات" : "Back to Notes" }
    var foldersAndVault: String { isArabic ? "المجلدات والخزنة" : "Folders & Vault" }

    // Search & Notes
    var searchNotes: String { isArabic ? "ابحث في الملاحظات…" : "Search notes…" }
    var clearSearch: String { isArabic ? "مسح البحث" : "Clear search" }
    var newNote: String { isArabic ? "ملاحظة جديدة" : "New note" }
    var untitledNote: String { isArabic ? "ملاحظة بدون عنوان" : "Untitled note" }
    var noNotesYet: String { isArabic ? "لا توجد ملاحظات بعد" : "No notes yet" }
    var noMatchingNotes: String { isArabic ? "لا توجد نتائج مطابقة" : "No matching notes" }
    var dropTextHint: String { isArabic ? "اضغط + لإنشاء ملاحظة أو اسحب نصًا هنا." : "Click + to add a note or drop text here." }
    var noFoldersYet: String { isArabic ? "لا توجد مجلدات بعد" : "No folders yet" }
    var newLabel: String { isArabic ? "جديد" : "New" }

    // Note Actions
    var pinNote: String { isArabic ? "تثبيت الملاحظة" : "Pin Note" }
    var unpinNote: String { isArabic ? "إلغاء التثبيت" : "Unpin Note" }
    var pinned: String { isArabic ? "مثبّتة" : "Pinned" }
    var foldNote: String { isArabic ? "طيّ الملاحظة" : "Fold Note" }
    var unfoldNote: String { isArabic ? "فتح الملاحظة" : "Unfold Note" }
    var noteColor: String { isArabic ? "لون الملاحظة" : "Note Color" }
    var moveToFolder: String { isArabic ? "نقل إلى مجلد" : "Move to Folder" }
    var deleteNote: String { isArabic ? "حذف الملاحظة…" : "Delete Note…" }
    var copyNote: String { isArabic ? "نسخ نص الملاحظة" : "Copy Note Text" }
    var copied: String { isArabic ? "تم النسخ" : "Copied" }
    var toggleMarkup: String { isArabic ? "إظهار/إخفاء علامات Markdown (⇧⌘R)" : "Toggle Markdown Markup (⇧⌘R)" }

    // Folder Actions
    var newFolder: String { isArabic ? "مجلد جديد" : "New folder" }
    var renameFolder: String { isArabic ? "إعادة تسمية المجلد…" : "Rename folder" }
    var pinFolder: String { isArabic ? "تثبيت المجلد" : "Pin Folder" }
    var unpinFolder: String { isArabic ? "إلغاء تثبيت المجلد" : "Unpin Folder" }
    var deleteFolder: String { isArabic ? "حذف المجلد…" : "Delete Folder…" }
    var folderDeleteMessage: String { isArabic ? "ستنتقل ملاحظات هذا المجلد إلى الوارد." : "Its notes will move to Inbox." }

    // Sync & Language
    var encryptedVault: String { isArabic ? "خزنة الأسرار المشفّرة" : "Encrypted Vault" }
    var vaultLockedSubtitle: String { isArabic ? "مقفلة • كلمات مرور ومفاتيح" : "Locked • Passwords & Keys" }
    var vaultUnlockedSubtitle: String { isArabic ? "مفتوحة" : "Unlocked" }
    var icloudSync: String { isArabic ? "مزامنة iCloud Drive" : "iCloud Drive Sync" }
    var onThisMac: String { isArabic ? "على هذا الماك" : "On this Mac" }
    var chooseIcloudHint: String { isArabic ? "اختر نفس مجلد iCloud Drive على كل جهاز ماك" : "Choose the same folder in iCloud Drive on each Mac" }
    var languageTitle: String { isArabic ? "اللغة والاتجاه" : "Language & Direction" }
    var launchAtLoginTitle: String { isArabic ? "التشغيل عند بدء النظام" : "Launch at Login" }
    var launchAtLoginOn: String { isArabic ? "مفعّل" : "Enabled" }
    var launchAtLoginOff: String { isArabic ? "معطّل" : "Off" }
    var launchAtLoginApproval: String { isArabic ? "يرجى السماح لتطبيق نوتة من إعدادات النظام ← عناصر تسجيل الدخول." : "Please allow Notah in System Settings → Login Items." }

    // Dialogs
    var namePlaceholder: String { isArabic ? "الاسم" : "Name" }
    var cancel: String { isArabic ? "إلغاء" : "Cancel" }
    var save: String { isArabic ? "حفظ" : "Save" }
    var delete: String { isArabic ? "حذف" : "Delete" }
    var dismiss: String { isArabic ? "إغلاق التنبيه" : "Dismiss message" }
    func deleteConfirm(_ title: String) -> String {
        isArabic ? "حذف «\(title)»؟" : "Delete \(title)?"
    }

    // Colors
    func tintName(_ tint: NoteRecord.Tint) -> String {
        switch tint {
        case .neutral: return isArabic ? "ورقي" : "Paper"
        case .amber: return isArabic ? "أصفر" : "Butter"
        case .fern: return isArabic ? "أخضر" : "Sage"
        case .sky: return isArabic ? "أزرق" : "Glacier"
        case .rose: return isArabic ? "وردي" : "Blush"
        case .lilac: return isArabic ? "بنفسجي" : "Mist"
        }
    }

    // Vault
    var vaultIsLocked: String { isArabic ? "الخزنة مقفلة" : "Vault is locked" }
    var vaultLocalHint: String { isArabic ? "الأسرار مشفّرة ومحفوظة محليًا على هذا الماك." : "Secrets are encrypted and stored on this Mac." }
    var unlockVault: String { isArabic ? "فتح الخزنة" : "Unlock Vault" }
    var lockVault: String { isArabic ? "قفل الخزنة" : "Lock vault" }
    var allSecrets: String { isArabic ? "كل الأسرار" : "All Secrets" }
    var allChip: String { isArabic ? "الكل" : "All" }
    var addSection: String { isArabic ? "قسم" : "Section" }
    var newSection: String { isArabic ? "قسم جديد" : "New section" }
    var renameSection: String { isArabic ? "إعادة تسمية القسم" : "Rename section" }
    var removeSection: String { isArabic ? "حذف القسم" : "Remove Section" }
    var newSecret: String { isArabic ? "سر جديد" : "New secret" }
    var addSecret: String { isArabic ? "إضافة سر" : "Add a secret" }
    var noSecretsYet: String { isArabic ? "لا توجد أسرار بعد" : "No secrets yet" }
    var copySecret: String { isArabic ? "نسخ السر" : "Copy secret" }
    var secretCopied: String { isArabic ? "تم نسخ السر إلى الحافظة." : "Secret copied to the clipboard." }
    var editAction: String { isArabic ? "تعديل…" : "Edit…" }
    var deleteSecretConfirm: String { isArabic ? "حذف هذا السر؟" : "Delete this secret?" }
    var encryptedBackups: String { isArabic ? "نسخ احتياطية مشفّرة" : "Encrypted backups" }
    var exportBackup: String { isArabic ? "تصدير نسخة مشفّرة…" : "Export Encrypted Backup…" }
    var restoreBackup: String { isArabic ? "استعادة نسخة مشفّرة…" : "Restore Encrypted Backup…" }
    var secretSheetTitle: String { isArabic ? "سر" : "Secret" }
    var titlePlaceholder: String { isArabic ? "العنوان" : "Title" }
    var typeLabel: String { isArabic ? "النوع" : "Type" }
    var sectionLabel: String { isArabic ? "القسم" : "Section" }
    var uncategorized: String { isArabic ? "بدون قسم" : "Uncategorized" }
    var usernamePlaceholder: String { isArabic ? "اسم المستخدم" : "Username" }
    var passwordPlaceholder: String { isArabic ? "كلمة المرور" : "Password" }
    var notesPlaceholder: String { isArabic ? "ملاحظات" : "Notes" }
    var reveal: String { isArabic ? "إظهار" : "Reveal" }
    var hide: String { isArabic ? "إخفاء" : "Hide" }
    var continueLabel: String { isArabic ? "متابعة" : "Continue" }
    var backupPassphrase: String { isArabic ? "كلمة مرور النسخة" : "Backup passphrase" }
    var confirmPassphrase: String { isArabic ? "تأكيد كلمة المرور" : "Confirm passphrase" }
    var exportPassphraseHint: String {
        isArabic ? "استخدم كلمة مرور من 12 حرفًا على الأقل. ستحتاجها لاستعادة النسخة."
                 : "Use a unique passphrase of at least 12 characters. You’ll need it to restore the backup."
    }
    var restorePassphraseHint: String {
        isArabic ? "أدخل كلمة المرور التي استخدمتها لتشفير النسخة."
                 : "Enter the passphrase you used to encrypt the backup."
    }
}
