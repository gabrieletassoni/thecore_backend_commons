# `ThecoreBackendCommons::DefaultModuleRegistry`

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (the default-module registry). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

Shared registry (ADR 0001/0002, `vendor/external/thecore/docs/adr/` in the host app) other gems use to register "default" modules that get `include`d automatically into every `ApplicationRecord` subclass **as it is defined**, instead of each gem independently overriding `inherited` or scanning `ApplicationRecord.subclasses` after boot (which misses classes not yet autoloaded in development).

```ruby
ThecoreBackendCommons::DefaultModuleRegistry.register(
  MyDefaultModule, # normally an ActiveSupport::Concern with an `included do ... end` block
  applies_to: ->(klass) { true } # optional; defaults to every subclass
)
```

Registered modules are `include`d, in registration order, into every `ApplicationRecord` subclass matching `applies_to`, at the moment the subclass is defined. `model_driven_api` and `thecore_ui_rails_admin` register their own default modules here (see ADR 0001) rather than each patching `ApplicationRecord.inherited` on their own — this gem is the shared hook point since it's the one the rest of the ecosystem already depends on. Both downstream registrations follow the exact same `config.to_prepare { DefaultModuleRegistry.register(...) }` shape as `default_module_registry.rb`'s own install, for the same eager-loading-ordering reason:

- `model_driven_api`'s `ModelDrivenApiDefaultJsonAttrs` (`config/initializers/default_json_attrs_registration.rb`) — gives every model a default `json_attrs = { except: [] }` with no explicit `Api::ModelName` concern required.
- `thecore_ui_rails_admin`'s `ThecoreUiRailsAdminDefaultNavigationConcern` (`config/initializers/concern_default_navigation.rb`) — gives every model a default RailsAdmin `navigation_label`/`navigation_icon` with no explicit `RailsAdmin::ModelName` concern required.

This gem's own model concerns use it too (3.14.0, GitHub #7), registered from the engine initializer `thecore_backend_commons.default_modules` (`lib/thecore_backend_commons/engine.rb`):

- `BaseApplicationRecordConcern` (rich content, assets, record-change messages, default `json_attrs` methods `assets_paths`/`rich_content_html`) on every named model except `ActiveStorage::*`/`ActionText::*`;
- `ThecoreBackendCommonsUserConcern` (push subscribers and sent push messages) on `User`.

Until 3.13 both were included by a post-boot scan of `ApplicationRecord.subclasses` in `after_initialize`, which reached only the models already loaded: all of them with eager loading (production, CI), none or few without (development, local tests), so local runs never exercised the concern. Three details:

- **Order.** The initializer runs `after: :load_config_initializers` (which matches every railtie's) and adds a `to_prepare` block, so these modules are registered after every other gem's defaults and included after them. That matters because `ModelDrivenApiDefaultJsonAttrs` sets `json_attrs` without merging, while `BaseApplicationRecordConcern` merges its `methods` into what is there. The dummy app's `config/initializers/overwriting_default_json_attrs.rb` stands for it in the tests.
- **Models defined before the hook** (required explicitly during boot, as the dummy app does with `User`) get these two modules right away, after their body, as before, through `DefaultModuleRegistry.apply_to(klass, only: mod)`, parents before children so an STI child inherits the module instead of including it twice. Only these two (`only:`): running every registered default after a class body would let an overwriting one wipe the model's own `json_attrs`. This catch-up is the only scan of `ApplicationRecord.descendants` allowed; it re-runs harmlessly on every `to_prepare` (reload), since `apply_to` never includes a module twice.
- **Limits** (of the registry, not new): a class gets the concern only if it has a name when `inherited` fires, so `Class.new(ApplicationRecord)` assigned to a constant afterwards does not; and an abstract intermediate that declares `self.abstract_class = true` in its body does get it (`inherited` runs before that line), as it did with the old scan, while its concrete models get it once by inheritance.
- **Consequences for a host**, compared with the old post-boot inclusion: a model's own concern now runs after the defaults, so a concern that assigns `json_attrs` without merging (e.g. `self.json_attrs = nil` in old generated templates, as thecore-example-items-importer's `ImportFile`/`ImportLog` do) is no longer topped up with `assets_paths`/`rich_content_html`; default methods come first in the `methods` list; and with `load_defaults` < 7.1 (reverse `after_commit` order) the concern's `after_commit` callbacks (`manage_assets`, `message_ok`) run after the model's own instead of before.

Tests: `test/models/base_application_record_concern_registration_test.rb`, green with and without `CI` (eager load).

Every default applied at `inherited` time composes safely with an explicit per-model concern: since `ApplicationRecord.inherited` fires before the subclass's own body executes, the default is always applied first and a later `include Api::ModelName`/`RailsAdmin::ModelName` in the class body always runs after, freely overriding it.

- **Wiring**: `ThecoreBackendCommons::DefaultModuleRegistry::InheritedHook` is prepended onto `ApplicationRecord.singleton_class` (via `.install!`) from `config/initializers/default_module_registry.rb`, inside `config.to_prepare` — **not** `config.after_initialize`. Rails runs `to_prepare` callbacks *before* `eager_load!`, while `after_initialize` runs *after* it (`Rails::Application::Finisher`); installing from `after_initialize` would miss every subclass eager-loaded in production. `to_prepare` also re-runs on every class reload in development — `install!` is idempotent (checks the singleton-class ancestor chain before prepending).
- **`inherited` composition**: `InheritedHook#inherited` calls `super` first, then `DefaultModuleRegistry.apply_to(subclass)` — this both lets ActiveRecord's own `inherited` (STI `base_class` bookkeeping) run first, and composes correctly with any other gem's pre-existing `inherited` hook elsewhere in the singleton-class ancestor chain.
- **Idempotency**: registering the same module object twice is a no-op (the original registration/`applies_to` is kept). `apply_to` never re-`include`s a module a class already has in its ancestor chain, so STI subclasses inherit a default module from their base class rather than being separately (re-)included.
- **Abstract classes**: `apply_to` is a no-op for any class where `klass.abstract_class?` is true. `ApplicationRecord` itself (`primary_abstract_class`) never receives default modules through this mechanism at all, structurally — `ApplicationRecord.inherited` only fires for classes inheriting *from* `ApplicationRecord`, never for `ApplicationRecord`'s own definition. Note: because Ruby's `inherited` hook fires *before* the new subclass's own body executes, a class that sets `self.abstract_class = true` as a body statement (rather than being `primary_abstract_class`) may transiently see defaults applied to it before that assignment takes effect — a general Ruby ordering constraint, not something `apply_to` can detect synchronously.
- **Test helper**: `DefaultModuleRegistry.reset!` clears all registrations — not for production use.

See `test/lib/thecore_backend_commons/default_module_registry_test.rb` for coverage of registration/application order, `applies_to` filtering, abstract/STI exclusion, `super` composition, and double-registration.
