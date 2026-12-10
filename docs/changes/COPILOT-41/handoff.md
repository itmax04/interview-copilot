# COPILOT-41: Handoff

ID: COPILOT-41-handoff · Branch: `feat/copilot-41-gluing-detector` (from `feat/copilot-40-real-word-restore` `2ca2def`).

## Done

## R-01 dictionary probe (2026-12-10, this Mac, `NSSpellChecker.shared`)
- `availableLanguages` has `uk` and `ru` (also `en`, `bg`, …). Both are usable with `checkSpelling(of:…language:)`.
- Known as expected: uk «потоку», «наслідування», «індексу», «поліморфізм», «транзакція», «рекурсія», «налагодження»;
  ru «потока», «индекса», «кэширование», «полиморфизм», «фреймворк», «докер», «сериализация», «рекурсия».
- Glued forms unknown in both: uk «відпотоку», «зпотоку», «дляінтерфейсу»; ru «отпотока», «напотоке», «дляинтерфейса».
- **Gaps in IT words** (unknown though correct): uk «кешування», «докер», «кубернетес», «фреймворк», «мікросервіс»,
  «інкапсуляція», «серіалізація», «багатопотоковість»; ru «наследование», «наследования», «транзакция», «инкапсуляция»,
  «микросервис», «многопоточность». Yet ru knows «транзакции», «инкапсуляцию» (other forms of the missing words).
- Spell-checker guesses do not tell a glued word from a gap (no «від потоку» guess; gaps get inflection neighbours, but so
  does «стекомі»), so guesses are not used.

## Executor decisions

## Checks

## Next
