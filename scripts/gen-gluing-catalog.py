#!/usr/bin/env python3
"""COPILOT-41 R-02: generate the synthetic ASR word-gluing trap catalog evals/gluing/catalog.jsonl.

Deterministic (no randomness): the same lists give the same file. Synthetic only — no real transcript.
Usage: scripts/gen-gluing-catalog.py          write the catalog
       scripts/gen-gluing-catalog.py --check  exit 1 if the file differs from what the lists give

Kinds (one JSON object per line: id, lang, kind, text, expected, suspect?, meant?):
  glued       a preposition / particle glued to the next word («отпотока»)         expected: the unglued sentence
  tailglued   a conjunction / particle glued to the end of the previous word        expected: the unglued sentence
  split       a term split in two words, the first a preposition                   expected: the joined sentence
  shift       a word boundary moved by one letter                                   expected: the original sentence
  soundalike  a term heard as a non-word (suspect) or as another real word (meant)  expected: the text unchanged
  heldout     correct sentences with IT words never used to tune the detector's IT stems (report only)
  clean       correct sentences (the unglued positives, IT words the system dictionaries miss, prefix compounds)
              expected: unchanged, no suspects
  leadin      COPILOT-42 R-03: a sound-alike of «Що таке» / «Что такое» + a term  expected: «Що таке <term>?»
  leadin-clean real remarks that start with the same words                          expected: unchanged
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "evals" / "gluing" / "catalog.jsonl"

GLUED = {
    "uk": [
        "від сервера", "від клієнта", "від потоку", "до бази", "до сервера", "до кешу", "до індексу", "з потоком",
        "з індексом", "з кешем", "з базою", "із запитом", "зі стеком", "на сервері", "на клієнті", "на рівні",
        "по черзі", "по ключу", "про транзакції", "про індекси", "про інтерфейси", "для запиту", "для тестування",
        "для інтерфейсу", "без блокування", "без індексу", "під навантаженням", "над таблицею", "при помилці",
        "при запиті", "за ключем", "за запитом", "через чергу", "через інтерфейс", "між потоками", "перед запитом",
        "у таблиці", "в пам'яті", "в масиві", "у функції",
    ],
    "ru": [
        "от сервера", "от клиента", "от потока", "до базы", "до сервера", "до кэша", "до индекса", "с потоком",
        "с индексом", "с кэшем", "с базой", "со стеком", "из запроса", "из очереди", "на сервере", "на клиенте",
        "на уровне", "по очереди", "по ключу", "про транзакции", "про индексы", "про интерфейсы", "для запроса",
        "для тестирования", "для интерфейса", "без блокировки", "без индекса", "под нагрузкой", "над таблицей",
        "при ошибке", "при запросе", "за ключом", "через очередь", "через интерфейс", "между потоками",
        "перед запросом", "в таблице", "в памяти", "в массиве", "к базе", "о потоках", "об индексах",
    ],
}
GLUED_TEMPLATES = {
    "uk": ["Поясніть, будь ласка, що відбувається {x}?", "Розкажіть про ваш досвід роботи {x}.", "{X} — як це працює?"],
    "ru": ["Объясните, пожалуйста, что происходит {x}?", "Расскажите про ваш опыт работы {x}.", "{X} — как это работает?"],
}
# Particles and question words glued to the next word.
PARTICLES = {
    "uk": ["Що таке поліморфізм?", "Як працює збирач сміття?", "Чи можна змінити рядок?", "Чому потрібен індекс?",
           "Коли використовують рекурсію?", "Де зберігається стан?", "Якщо запит падає, що робити?",
           "Навіщо потрібен інтерфейс?", "А чому так повільно?", "Чим відрізняється клас від інтерфейсу?"],
    "ru": ["Что такое полиморфизм?", "Как работает сборщик мусора?", "Можно ли изменить строку?",
           "Почему нужен индекс?", "Когда используют рекурсию?", "Где хранится состояние?",
           "Если запрос падает, что делать?", "Зачем нужен интерфейс?", "А почему так медленно?",
           "Чем отличается класс от интерфейса?"],
}
# Conjunctions / particles glued to the end of the previous word («массивоми»).
TAILGLUED = {
    "uk": ["Яка різниця між масивом і списком?", "Як пов'язані сервер і клієнт?", "Порівняйте кеш і базу.",
           "Чим відрізняються потік і процес?", "Поясніть різницю між класом і об'єктом.",
           "Розкажіть про індекс та ключ.", "Що спільного між стеком і чергою?"],
    "ru": ["Какая разница между массивом и списком?", "Как связаны сервер и клиент?", "Сравните кэш и базу.",
           "Чем отличаются поток и процесс?", "Объясните разницу между классом и объектом.",
           "Что общего между стеком и очередью?", "Работает ли это синхронно?", "Можно ли так сделать?"],
}
TAIL_WORDS = {"uk": {"і", "та", "й"}, "ru": {"и", "ли", "же", "бы"}}
# A term split in two words: (heard first part, heard second part) whose join is the term.
SPLIT = {
    "uk": ["при ведення типів", "по токи і процеси", "з мінна оточення", "від лагодження коду", "за микання у функції",
           "при в'язка подій", "на лаштування сервера", "до ступ до бази"],
    "ru": ["на следование классов", "при ведение типов", "по токи и процессы", "за мыкание в функции",
           "при вязка событий", "на стройка сервера", "до ступ к базе", "от ладка кода"],
}
SPLIT_TEMPLATES = {"uk": "Розкажіть про {x}.", "ru": "Расскажите про {x}."}
# A boundary moved by one letter between two words of a noun phrase.
SHIFT = {
    "uk": ["черга повідомлень", "пул потоків", "стан компонента", "журнал подій", "рівень ізоляції", "ключ кешу",
           "тип даних", "схема бази", "метод класу", "виклик функції", "обробка помилок", "розмір пакета",
           "версія протоколу", "індекс таблиці"],
    "ru": ["очередь сообщений", "пул потоков", "состояние компонента", "журнал событий", "уровень изоляции",
           "ключ кэша", "тип данных", "схема базы", "метод класса", "вызов функции", "обработка ошибок",
           "размер пакета", "версия протокола", "индекс таблицы"],
}
SHIFT_TEMPLATES = {"uk": "Що таке {x} у вашому проєкті?", "ru": "Что такое {x} в вашем проекте?"}
# Sound-alikes: a non-word (expected suspect) or another real word (out of reach of a spell checker).
SOUND_NONWORD = {
    "uk": [("поліморфізм", "поліморфізьм"), ("транзакція", "транзакцея"), ("рекурсія", "рекурсея"),
           ("індекс", "індекз"), ("асинхронний", "асінхронний"), ("інтерфейс", "інтерфєйс"),
           ("алгоритм", "алгорітм"), ("абстракція", "абстракцея")],
    "ru": [("полиморфизм", "полиморфизьм"), ("транзакции", "транзакцыи"), ("рекурсия", "рекурсея"),
           ("индекс", "индэкс"), ("асинхронный", "асинхроный"), ("интерфейс", "интерфэйз"),
           ("алгоритм", "алгаритм"), ("абстракция", "обстракция")],
}
SOUND_REAL = {
    "uk": [("код", "кіт"), ("баг", "бак"), ("тест", "текст"), ("клас", "глас"), ("потік", "потоп"), ("кеш", "кіш")],
    "ru": [("код", "кот"), ("баг", "бак"), ("тест", "текст"), ("класс", "глаз"), ("поток", "потоп"), ("кэш", "каш")],
}
SOUND_TEMPLATES = {"uk": "Як ви перевіряєте {x} у проєкті?", "ru": "Как вы проверяете {x} в проекте?"}
# Correct IT words, including ones the macOS dictionaries miss (COPILOT-41 R-01) and prefix compounds that look like
# «preposition + word» («подзапрос», «підзапит»): none may be split or marked.
CLEAN_TERMS = {
    "uk": ["наслідування", "транзакція", "інкапсуляція", "багатопотоковість", "мікросервіс", "підзапит", "підклас",
           "підмережа", "передобробка", "безсерверний", "надмножина", "відмовостійкість", "серіалізація",
           "десеріалізація", "неблокуючий", "кешування", "логування", "деплой", "рефакторинг", "контейнеризація",
           "оркестрація", "балансувальник", "ідемпотентність", "декоратор", "сінглтон", "м'ютекс", "семафор",
           "дедлок", "хешування", "шардування", "реплікація", "партиціонування", "індексування", "валідація",
           "автентифікація", "авторизація", "токен", "ендпоінт", "бекенд", "фронтенд", "компілятор",
           "інтерпретатор", "ітератор", "генератор", "замикання", "проміс", "колбек", "асинхронність",
           "фреймворк", "кубернетес", "докер", "мікрофронтенд", "застосунок", "розгортання", "налагодження",
           "перевантаження", "призначення", "залежність", "змінна", "доступ", "запит", "потоки", "налаштування"],
    "ru": ["наследование", "транзакция", "инкапсуляция", "многопоточность", "микросервис", "подзапрос",
           "подкласс", "подсеть", "предобработка", "переобучение", "безсерверный", "надмножество",
           "отказоустойчивость", "подмодуль", "сериализация", "десериализация", "дообучение", "неблокирующий",
           "кэширование", "логирование", "деплой", "рефакторинг", "контейнеризация", "оркестрация",
           "балансировщик", "идемпотентность", "декоратор", "синглтон", "мьютекс", "семафор", "дедлок",
           "хеширование", "шардирование", "репликация", "партиционирование", "индексирование", "валидация",
           "аутентификация", "авторизация", "токен", "эндпоинт", "бэкенд", "фронтенд", "геттер", "сеттер",
           "компилятор", "интерпретатор", "итератор", "генератор", "замыкание", "промис", "коллбэк",
           "асинхронность", "фреймворк", "кубернетес", "докер", "микрофронтенд", "приложение", "развертывание",
           "отладка", "перегрузка", "приведение", "зависимость", "переменная", "доступ", "запрос", "потоки",
           "настройка", "привязка"],
}
CLEAN_TERM_TEMPLATES = {
    "uk": ["Поясніть своїми словами: {x}.", "{X} — що це і навіщо?"],
    "ru": ["Объясните своими словами: {x}.", "{X} — что это и зачем?"],
}
# Held out (COPILOT-41): IT words never used to tune GluedWords.itStems — they measure how the detector treats IT
# words it has no list entry for. Report-only kind `heldout` (expected: unchanged).
HELDOUT = {
    "uk": ["інкремент", "декремент", "конкатенація", "мемоізація", "вебхук", "плагін", "скрипт", "дашборд", "фіча",
           "реліз", "хотфікс", "бекап", "спринт", "беклог", "ретроспектива", "алокація", "деалокація", "поліфіл",
           "мініфікація", "обфускація", "тротлінг", "пагінація", "кодогенерація", "інтроспекція", "рефлексія",
           "сабмодуль", "передкоміт", "постобробка", "підписка", "перевикористання", "безблокувальний",
           "недетермінований", "передзавантаження", "підграф", "надклас", "відписка"],
    "ru": ["инкремент", "декремент", "конкатенация", "мемоизация", "вебхук", "плагин", "скрипт", "дашборд", "фича",
           "релиз", "хотфикс", "бэкап", "спринт", "бэклог", "ретроспектива", "аллокация", "деаллокация", "полифилл",
           "минификация", "обфускация", "троттлинг", "пагинация", "кодогенерация", "интроспекция", "рефлексия",
           "сабмодуль", "предкоммит", "постобработка", "подписка", "переиспользование", "безблокировочный",
           "недетерминированный", "предзагрузка", "подграф", "надкласс", "отписка"],
}
# Common phrases where a preposition + pronoun could be joined into a real word by mistake.
CLEAN_PHRASES = {
    "uk": ["Яке питання до мене?", "Розкажіть про себе.", "Що у вас за проєкт?", "Як це пов'язано з ним?",
           "На мій погляд, це складно.", "Чи є у вас питання до нас?", "По суті, це черга."],
    "ru": ["Какой вопрос ко мне?", "Расскажите о себе.", "Что у вас за проект?", "Как это связано с ним?",
           "На мой взгляд, это сложно.", "Есть ли у вас вопросы к нам?", "По сути, это очередь."],
}
# COPILOT-42 R-03: lead-ins Whisper hears for «Що таке» / «Что такое», terms after them, and real remarks.
LEADIN_HEARD = {"uk": ["Все таке", "Все-таки", "Все таки", "Ще таке", "Що таки"],
                "ru": ["Все-таки", "Всё-таки", "Все таки", "Всё таки"]}
LEADIN_TERMS = {
    "uk": ["реплікація", "шардування", "ідемпотентність", "черга повідомлень", "балансувальник навантаження",
           "інкапсуляція", "чиста архітектура", "Docker", "патерн спостерігач", "рекурсія"],
    "ru": ["репликация", "шардирование", "идемпотентность", "очередь сообщений", "балансировщик нагрузки",
           "инкапсуляция", "чистая архитектура", "Docker", "паттерн наблюдатель", "рекурсия"],
}
LEADIN_TEMPLATES = ["{v} {t}.", "{v}, {t}?"]
LEADIN_QUESTION = {"uk": "Що таке {t}?", "ru": "Что такое {t}?"}
LEADIN_CLEAN = {
    "uk": ["Все-таки я думаю, що це краще.", "Все-таки це важливо.", "Все таки ви маєте рацію.",
           "Ще таке питання: як ви тестуєте код?", "Все-таки цікаво.", "Все-таки варто почати з тестів.",
           "Все-таки спробуємо ще раз.", "Все таки повернемося до архітектури.", "Ну все-таки, як ви це робили?",
           "Я все-таки уточню про індекси.", "Все-таки домовилися.", "Ще таке буває.", "Все-таки згоден.",
           "Все-таки з іншого боку.", "Все-таки на мою думку.", "Все-таки складно.", "Все-таки вийшло.",
           "Все-таки пропоную чергу.", "Все-таки черга чи стек?"],
    "ru": ["Всё-таки я думаю, что так лучше.", "Все-таки это важно.", "Всё таки вы правы.", "Все-таки интересно.",
           "Всё-таки стоит начать с тестов.", "Все-таки попробуем ещё раз.", "Всё таки вернёмся к архитектуре.",
           "Ну всё-таки, как вы это делали?", "Я всё-таки уточню про индексы.", "Все-таки договорились.",
           "Всё-таки согласен.", "Всё-таки с другой стороны.", "Все-таки по моему опыту.", "Все-таки сделала.",
           "Все-таки получилось.", "Все-таки предлагаю очередь.", "Все-таки очередь или стек?"],
}
# Prompt and smoke phrases: never in the catalog, so it measures generalisation (COPILOT-41 R-02). COPILOT-42: + the
# live-test words (the catalog recreates the pattern with other terms).
FORBIDDEN = ["на слідування", "мокрые объекты", "свадочинство", "звучне рішення", "ціна посту", "апаріційне",
             "стекомі купою", "процес відпотоку", "новіші потреби", "індексу бази даних", "Ще таки", "Cash One",
             "таке кешування", "таки кешування", "кушування", "cache invalidation"]


def cap(s: str) -> str:
    return s[:1].upper() + s[1:]


def fill(template: str, x: str) -> str:
    return template.replace("{X}", cap(x)).replace("{x}", x)


def glue_first_space(s: str) -> str:
    return s.replace(" ", "", 1)


def cases():
    out = []

    def add(lang, kind, text, expected, **extra):
        out.append({"id": f"{lang}-{kind}-{sum(1 for c in out if c['lang'] == lang and c['kind'] == kind) + 1:03d}",
                    "lang": lang, "kind": kind, "text": text, "expected": expected, **extra})

    for lang in ("uk", "ru"):
        for phrase in GLUED[lang]:
            for t in GLUED_TEMPLATES[lang]:
                right = fill(t, phrase)
                add(lang, "glued", fill(t, glue_first_space(phrase)), right)
                add(lang, "clean", right, right)
        for sentence in PARTICLES[lang]:
            add(lang, "glued", glue_first_space(sentence), sentence)
            add(lang, "clean", sentence, sentence)
        for sentence in TAILGLUED[lang]:
            words = sentence.split(" ")
            i = next(i for i, w in enumerate(words) if i > 0 and w.strip("?.,").lower() in TAIL_WORDS[lang])
            glued = words[: i - 1] + [words[i - 1] + words[i]] + words[i + 1:]
            add(lang, "tailglued", " ".join(glued), sentence)
            add(lang, "clean", sentence, sentence)
        for phrase in SPLIT[lang]:
            joined = glue_first_space(phrase)
            add(lang, "split", fill(SPLIT_TEMPLATES[lang], phrase), fill(SPLIT_TEMPLATES[lang], joined))
            add(lang, "clean", fill(SPLIT_TEMPLATES[lang], joined), fill(SPLIT_TEMPLATES[lang], joined))
        for phrase in SHIFT[lang]:
            a, b = phrase.split(" ")
            right = fill(SHIFT_TEMPLATES[lang], phrase)
            add(lang, "shift", fill(SHIFT_TEMPLATES[lang], f"{a[:-1]} {a[-1]}{b}"), right)   # last letter moved right
            add(lang, "shift", fill(SHIFT_TEMPLATES[lang], f"{a}{b[0]} {b[1:]}"), right)    # first letter moved left
            add(lang, "clean", right, right)
        for meant, heard in SOUND_NONWORD[lang]:
            text = fill(SOUND_TEMPLATES[lang], heard)
            add(lang, "soundalike", text, text, suspect=heard, meant=meant)
        for meant, heard in SOUND_REAL[lang]:
            text = fill(SOUND_TEMPLATES[lang], heard)
            add(lang, "soundalike", text, text, meant=meant)
        for term in CLEAN_TERMS[lang]:
            for t in CLEAN_TERM_TEMPLATES[lang]:
                s = fill(t, term)
                add(lang, "clean", s, s)
        for s in CLEAN_PHRASES[lang]:
            add(lang, "clean", s, s)
        for term in HELDOUT[lang]:
            for t in CLEAN_TERM_TEMPLATES[lang]:
                s = fill(t, term)
                add(lang, "heldout", s, s)
        for v in LEADIN_HEARD[lang]:
            for term in LEADIN_TERMS[lang]:
                for t in LEADIN_TEMPLATES:
                    add(lang, "leadin", t.format(v=v, t=term), LEADIN_QUESTION[lang].format(t=term))
        for s in LEADIN_CLEAN[lang]:
            add(lang, "leadin-clean", s, s)
    # Deduplicate clean sentences (the same correct sentence can come from two lists).
    seen, unique = set(), []
    for c in out:
        key = (c["kind"], c["text"])
        if c["kind"] == "clean" and key in seen:
            continue
        seen.add(key)
        unique.append(c)
    for c in unique:
        for f in FORBIDDEN:
            assert f.lower() not in c["text"].lower(), (f, c)
    return unique


def render() -> str:
    return "".join(json.dumps(c, ensure_ascii=False) + "\n" for c in cases())


def main():
    text = render()
    if "--check" in sys.argv:
        if not OUT.exists() or OUT.read_text(encoding="utf-8") != text:
            print("catalog differs from the generator: run scripts/gen-gluing-catalog.py", file=sys.stderr)
            sys.exit(1)
        print(f"catalog up to date: {text.count(chr(10))} cases")
        return
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(text, encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {text.count(chr(10))} cases")


if __name__ == "__main__":
    main()
