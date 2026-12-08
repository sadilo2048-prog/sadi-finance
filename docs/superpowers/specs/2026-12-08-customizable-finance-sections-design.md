# Customizable Finance Sections — Design

## Intent
Let the user organize records into named finance sections rather than being limited to the built-in Personal/Work categories.

## Goals
- Start with the existing default sections «شخصی» and «کاری».
- Allow adding a section, renaming an existing section, choosing its icon, and changing its order.
- Persist section definitions locally in SharedPreferences and keep them available offline.
- Include section names/icons/order in local backup version 3 and restore them while remaining compatible with version 1 and 2 backups.
- Preserve existing records when a section is renamed by updating their category label; keep stable section IDs so order/icon changes do not detach records.
- Use the same section list in new-record, single-record edit, and whole-case edit forms.
- Keep existing data fields and Supabase schema unchanged; category remains a text field.

## Non-goals
- No deletion of sections in this phase, avoiding accidental orphaning of existing records.
- No Supabase schema migration or new server-side tables.
- No new navigation destination; section management is opened from the dashboard and record forms.

## Approaches considered
1. Persist only a list of category strings. This is small but cannot reliably preserve identity when renaming and associating icons.
2. Persist section objects with stable IDs, names, and icon keys, while keeping the existing record category text for compatibility. This supports rename mapping and preserves the existing database schema.
3. Add a new server-side category table and foreign keys. This is more complex and would require migrations and offline conflict handling.

## Selected approach
Use approach 2. Store section objects in a versioned SharedPreferences key. Map old and new names by stable section ID when renaming, update matching local record category values, and persist the updated records through the existing save path. Any legacy category value found during load is retained as a fallback section rather than discarded.

## UI
- A management dialog with a reorderable list, section icon, name, edit action, and add action.
- A small icon chooser with a fixed set of clear Material icons.
- Category dropdowns display the current user-defined sections and their icons.

## Acceptance criteria
- New section appears in all record forms after save and remains after restart.
- Renaming a section updates matching records without changing their IDs, amounts, due dates, payments, or case IDs.
- Choosing a different icon and reordering sections persists across restart.
- Existing «شخصی» and «کاری» data remains available and untouched unless explicitly renamed.
- No database or signing changes.
- Focused model/widget tests, full Flutter tests, analysis, and release APK build pass.
