"""Task-level checks: did the cleanup actually do the job?

CER/WER compare against ONE reference wording, so a valid alternative ("8 pm" vs "8:00 pm") looks wrong.
These checks look at the job itself instead:

- filler_removal   share of unambiguous fillers in the raw text (um, uh, you know, I mean...) that are gone
- content_kept     share of the reference's meaningful words present in the output (catches deleted content)
- invented         share of the output's meaningful words that appear in neither the raw text nor the reference
                   (catches made-up content)
- leaked           share of words the speaker cancelled (in raw, not in reference: e.g. "seven" in
                   "seven, no, eight") that still appear in the output (catches unapplied self-corrections)
- untouched        for already-clean inputs: output identical to input
- format_ok        no markdown, code fences, think tags, or empty output

Number words are mapped to digits first, so "eight" and "8" count as the same word.
"""
import re

UNAMBIGUOUS_FILLERS = ["um", "uh", "er", "erm", "uhm", "umm", "hmm", "mm", "you know", "i mean"]

STOPWORDS = set("""
a an the and or but so if then than that this these those to of in on at by for with from as into onto about over
is are was were be been being am do does did have has had i you he she it we they me him her us them my your his its
our their mine yours what which who whom whose when where why how all any both each few more most other some such no
not only own same too very can will just should would could shall may might must s t don doesn didn isn aren wasn
weren won wouldn couldn shouldn o re ve ll d m up out off again further once here there also yeah ok okay oh well
like basically actually really sort kind right gonna wanna got get let lets let's it's i'm that's there's what's
""".split()) | {w for f in UNAMBIGUOUS_FILLERS for w in f.split()}

_NUM = {
    "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7",
    "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "thirteen": "13", "fourteen": "14",
    "fifteen": "15", "sixteen": "16", "seventeen": "17", "eighteen": "18", "nineteen": "19", "twenty": "20",
    "thirty": "30", "forty": "40", "fifty": "50", "sixty": "60", "seventy": "70", "eighty": "80", "ninety": "90",
    "hundred": "100", "thousand": "1000", "first": "1st", "second": "2nd", "third": "3rd", "fourth": "4th",
    "fifth": "5th", "sixth": "6th", "seventh": "7th", "eighth": "8th", "ninth": "9th", "tenth": "10th",
}
_WORD = re.compile(r"[a-z0-9]+(?:'[a-z]+)?")


def words(text: str) -> list[str]:
    return [_NUM.get(w, w) for w in _WORD.findall(text.lower().replace("’", "'"))]


def content(text: str) -> set[str]:
    return {w for w in words(text) if w not in STOPWORDS and len(w) > 1 or w.isdigit()}


def count_fillers(text: str) -> int:
    t = " " + " ".join(_WORD.findall(text.lower())) + " "
    return sum(t.count(f" {f} ") for f in UNAMBIGUOUS_FILLERS)


def task_scores(raw: str, ref: str, out: str, category: str = "") -> dict:
    out = out or ""
    r_c, ref_c, out_c = content(raw), content(ref), content(out)
    raw_f, out_f = count_fillers(raw), count_fillers(out)
    cancelled = r_c - ref_c
    res = {
        "filler_removal": (1 - min(out_f, raw_f) / raw_f) if raw_f else None,
        "content_kept": len(ref_c & out_c) / len(ref_c) if ref_c else None,
        "invented": len(out_c - r_c - ref_c) / len(out_c) if out_c else 0.0,
        "leaked": len(cancelled & out_c) / len(cancelled) if cancelled else None,
        "untouched": (out.strip() == raw.strip()) if category == "already_clean" else None,
        "format_ok": bool(out.strip()) and not re.search(r"```|`|\*\*|<think>|</think>|^#", out, flags=re.M),
    }
    return res
