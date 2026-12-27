"""Python model of the talking-screen rules (the asm in talkrules.asm must agree with it)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import make_dialogue  # noqa: E402
import make_place  # noqa: E402

_DATA = {}


def data(place='cinderhill'):
    """make_place.load() of a location"""
    if place not in _DATA:
        _DATA[place] = make_place.load(place)
    return _DATA[place]


class Talk:
    """One person's conversation state plus the squad's Known list (word ids) and the flags set."""

    def __init__(self, letter, known=None, flags=(), place='cinderhill'):
        self.p = data(place)['people'][letter]
        self.keywords = data(place)['keywords']
        self.asked = set()
        self.held = set()
        self.known = list(known) if known is not None else list(data(place)['known_ids'])
        self.flags = set(flags)

    def enter(self):
        return self.p['greet']

    def holding_back(self):
        return bool(self.held)

    def open(self, topic):
        """Any one of the topic's needs is enough: a word on the Known list, or a flag."""
        met = [n.removeprefix('flag ') in self.flags if n.startswith('flag ')
               else self.keywords.index(n) in self.known for n in topic['needs']]
        return not met or any(met)

    def ask(self, word):
        for name in self.p['order']:
            t = self.p['topics'][name]
            if any(make_dialogue.matches(word, k) for k in t['keys']):
                if not self.open(t):
                    self.held.add(name)
                    return t['else']
                self.held.discard(name)
                self.asked.add(name)
                for w in t['reveals']:
                    i = self.keywords.index(w)
                    if i not in self.known:
                        self.known.append(i)
                return t['say']
        return self.p['unknown']
