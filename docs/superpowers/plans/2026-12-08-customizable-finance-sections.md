# Customizable Finance Sections Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add offline user-managed finance sections with names, icons, and order, preserving records on rename.

**Architecture:** A typed FinanceSection model stores stable ID, display name, and an icon key. A standalone manager widget handles add/edit/reorder. The main app persists the section list in SharedPreferences and continues storing the section display name in each record's existing category field for backward and Supabase compatibility.

**Tech Stack:** Flutter, Dart, SharedPreferences, flutter_test.

**Spec:** docs/superpowers/specs/2026-12-08-customizable-finance-sections-design.md

## Global Constraints
- Do not change Supabase schema, auth, cloud-sync protocol, or signing.
- Do not delete records, payment history, case IDs, or existing category data.
- Keep existing category strings and legacy values readable.
- No runtime dependencies.

## Review Focus
- Stable IDs survive rename/reorder.
- Duplicate or blank names are rejected.
- Existing records with legacy category values are preserved on load.
- New/edit/case-edit forms use the same dynamic ordered section list.
- Rename updates every matching active record and persists through the existing save path.

---

### Task 1: Section model and tests

**Files:**
- Create: lib/finance_section.dart
- Test: test/finance_section_test.dart

- [ ] Write failing tests for default sections, JSON round-trip, and unknown icon fallback.
- [ ] Run focused tests and observe the expected failure.
- [ ] Implement the typed section model and fixed icon catalog.
- [ ] Run focused tests and verify pass.

### Task 2: Section manager widget and tests

**Files:**
- Create: lib/finance_sections_manager.dart
- Test: test/finance_sections_manager_test.dart

- [ ] Write widget tests for adding a section, renaming it, selecting an icon, and reordering.
- [ ] Run focused tests and observe the expected failure.
- [ ] Implement the manager dialog and icon chooser.
- [ ] Run focused tests and verify pass.

### Task 3: Main app integration

**Files:**
- Modify: lib/main.dart
- Modify: pubspec.yaml
- Modify: test/finance_sections_manager_test.dart only if a regression seam is needed.

- [ ] Load and persist sections with a versioned SharedPreferences key; preserve unknown legacy category names.
- [ ] Use dynamic sections in add, edit-item, and edit-case dialogs.
- [ ] Add dashboard entry point for section management.
- [ ] When a section is renamed, update matching record category strings and save records; do not modify any other record fields.
- [ ] Include section definitions in backup version 3; restore versions 1, 2, and 3 without losing legacy category values, and roll back local state if restore persistence fails.
- [ ] Add a What's New entry and bump version to 0.4.1+21.
- [ ] Run focused tests, full Flutter tests, flutter analyze --no-fatal-infos, and release APK build.
- [ ] Open a draft PR targeting feature/finance-control-center; do not merge without user approval and device QA.
