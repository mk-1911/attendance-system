upgrade.sql — لقاعدة بيانات فيها بيانات موجودة فقط.

لا تشغّله على قاعدة جديدة. على تثبيت جديد نفّذ 1_install.sql ثم 2_hudoori-admin-ui-v2.sql ثم 3_admin-settings.sql، ولا تشغّل هذا الملف.
هذا الملف يرقّي مخطط login قديم دون حذفه، ولا يضيف جدول system_settings؛ نفّذ 3_admin-settings.sql بعده.
