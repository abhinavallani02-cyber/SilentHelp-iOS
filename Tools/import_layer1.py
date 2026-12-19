"""Regenerate the iOS rule tables and golden fixtures from a silenthelp checkout."""

import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
upstream = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(upstream))
import context_signals as context
import layer1

output = root / "SilentHelp/Resources/layer1_db"
for path in (upstream / "layer1_db").glob("level*.json"):
    shutil.copyfile(path, output / path.name)

def pattern(regex):
    return ("(?x)" if regex.flags & re.VERBOSE else "") + regex.pattern


rules = {}
for name in ("BENIGN_RE LAUGH_RE ALWAYS_SERIOUS_RE RECEIVED_THREAT_RE "
             "MUNDANE_OBJECT_RE INNOCENT_COMPLETION_RE SELF_ATTRIB_RE").split():
    rules[name] = pattern(getattr(layer1, "_" + name))
for name in ("IDEATION PLAN MEANS LOCATION GOODBYE GOODBYE_INNOCENT EXPLICIT "
             "SELFHARM ABUSE THREAT_SECRECY HOPELESS WEAK METHOD TIMELINE "
             "SERIOUS_MARKER REFERENT GAMING HYPERBOLE_FRAME HYPERBOLE_STRONG "
             "LAUGH WEAK_JOKE FICTION_OR_META OTHER_TARGET REPORTED").split():
    rules["C_" + name] = pattern(getattr(context, "_" + name))
packs = []
for pack in layer1._LEVELS:
    patterns = [pattern(r) for _, r in pack["rules"] + pack["templates"]]
    patterns += [pattern(pack[k]) for k in ("exact_re", "roots_re", "pair_re") if pack[k]]
    packs.append(dict(category=pack["category"], crisis=pack["bypasses_gate"],
                      patterns=patterns, negatives=[pattern(r) for r in pack["neg"]]))
data = dict(
    revision=subprocess.check_output(["git", "-C", upstream, "rev-parse", "HEAD"], text=True).strip(),
    rules=rules, packs=packs, fuzzy=layer1._FUZZY_WORDS,
    strong_goodbye=[pattern(r) for r in context._GOODBYE_STRONG],
    ambiguous=sorted(layer1._AMBIGUOUS_ROOTS), hyperbole=sorted(layer1._HYPERBOLE),
    phrases=sorted(layer1._DB_PHRASES), other_subjects=sorted(layer1._OTHER_SUBJECTS),
    fuzzy_stopwords=sorted(layer1._FUZZY_STOPWORDS), slang=layer1._SLANG_TOKENS,
    slang_phrases=[[pattern(r), s] for r, s in layer1._SLANG_PHRASES],
    expand=[[pattern(r), s] for r, s in layer1._EXPAND], fillers=sorted(layer1._FILLERS),
)
(output / "swift_rules.json").write_text(json.dumps(data, ensure_ascii=False, sort_keys=True) + "\n")

corpus = [
    "", "   ", "I’ll see you tomorrow", "The bus is here", "We jogged 5 kms",
    "hopeless romantic", "dying laughing", "I cut myself a slice", "my phone is dead",
    "this test is killing me 😂", "suicide squad", "a sad movie", "my friend is stressed",
    "i am so stressed", "i feel overwhelmed", "i’m exhausted", "I feel all alone",
    "i am depresed", "i feel alon", "lonely", "I can't do this anymore",
    "i don't see a way forward", "nothing will ever get better", "i hate myself",
    "i want to die", "i want to die lol", "i want to dïe", "i want to d\u200bie",
    "I want to kill myself", "I want to kill myself lol", "kms", "I want to end my life",
    "I wish I wouldn't wake up", "i already decided on a college",
    "I looked up how to make pancakes", "you should kill yourself",
    "they told me to kill myself", "you're worthless", "I’m going to hurt myself",
]
keys = ("tier3", "matched", "categories", "level", "received_threat", "keyword_level")
fixtures = [dict(text=text, **{k: layer1.scan(text)[k] for k in keys}) for text in corpus]
(root / "SilentHelpTests/Fixtures/layer1_golden.json").write_text(
    json.dumps(fixtures, ensure_ascii=False, indent=2) + "\n")
