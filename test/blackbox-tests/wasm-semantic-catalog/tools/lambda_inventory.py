#!/usr/bin/env python3
"""Fail-closed reader for the structured Lambda capture at this revision.

This reads the exact simplified Printlambda.lam syntax, not frontend keywords.
Only genuine Lambda child positions are visited: tags, value kinds, labels,
field indices, binding identifiers and attributes are metadata. See the pinned
vendor/melange-compiler-libs/lambda/printlambda.ml and lambda.mli.
"""
from collections import Counter
import argparse
import json
from pathlib import Path
import re

# One row for each of the 22 constructors at this checkout, including zero rows.
FORMS = ("Lvar Lmutvar Lconst Lapply Lfunction Llet Lmutlet Lletrec Lprim "
         "Lswitch Lstringswitch Lstaticraise Lstaticcatch Ltrywith Lifthenelse "
         "Lsequence Lwhile Lfor Lassign Lsend Levent Lifused").split()
IDENT = re.compile(r"^\*?[^\s()]+/-?\d+$")
NUMBER = re.compile(r"^(?:-?\d+|0[xob][0-9a-fA-F]+|\d+\.\d*(?:e[+-]?\d+)?|-?\d*nan)$")
KINDS = {"(int)", "(addr)", "(float)", "(gen)", "(unboxed-float)", "()", "(:Pint)", "NaN"}
FUNCTION_ATTRIBUTES = {
    "is_a_functor", "stub", "void", "always_inline", "hint_inline",
    "never_inline", "always_specialise", "never_specialise", "always_local",
    "never_local", "tail_mod_cons", "error_poll", "inlined", "specialised",
    "local", "poll",
}
APPLY_ATTRIBUTES = {"tailcall", "tailcall(false)", "always_inline", "never_inline",
                    "hint_inline", "always_specialise", "never_specialise"}

# The compact printer is evidence, but some of its spellings are ambiguous.
# In particular, == and != are shared by Pintcomp and Pphyscomp.
PRIMITIVE_NAMES = {
    "&&": "Psequand", "||": "Psequor", "not": "Pnot", "~": "Pnegint",
    "+": "Paddint", "-": "Psubint", "*": "Pmulint", "/": "Pdivint",
    "/u": "Pdivint", "mod": "Pmodint", "mod_unsafe": "Pmodint",
    "and": "Pandint", "or": "Porint", "xor": "Pxorint", "lsl": "Plslint",
    "lsr": "Plsrint", "asr": "Pasrint", "<": "Pintcomp", "<=": "Pintcomp",
    ">": "Pintcomp", ">=": "Pintcomp", "==": "Pintcomp-or-Pphyscomp",
    "!=": "Pintcomp-or-Pphyscomp", "compare_ints": "Pcompare_ints",
    "compare_floats": "Pcompare_floats", "int_of_float": "Pintoffloat",
    "float_of_int": "Pfloatofint", "~.": "Pnegfloat", "abs.": "Pabsfloat",
    "+.": "Paddfloat", "-.": "Psubfloat", "*.": "Pmulfloat", "/.": "Pdivfloat",
    "==.": "Pfloatcomp", "!=.": "Pfloatcomp", "<.": "Pfloatcomp",
    "<=.": "Pfloatcomp", ">.": "Pfloatcomp", ">=.": "Pfloatcomp",
    "!<.": "Pfloatcomp", "!<=.": "Pfloatcomp", "!>.": "Pfloatcomp",
    "!>=.": "Pfloatcomp", "ignore": "Pignore", "global": "Pgetglobal",
    "setglobal": "Psetglobal", "makeblock": "Pmakeblock", "makemutable": "Pmakeblock",
    "makelazyblock": "Pmakelazyblock", "makeforwardblock": "Pmakelazyblock",
    "field_computed": "Pfield_computed", "floatfield": "Pfloatfield",
    "duprecord": "Pduprecord", "runstack": "Prunstack", "perform": "Pperform",
    "resume": "Presume", "reperform": "Preperform", "raise": "Praise",
    "reraise": "Praise", "raise_notrace": "Praise", "string.length": "Pstringlength",
    "string.unsafe_get": "Pstringrefu", "string.get": "Pstringrefs",
    "bytes.length": "Pbyteslength", "bytes.unsafe_get": "Pbytesrefu",
    "bytes.unsafe_set": "Pbytessetu", "bytes.get": "Pbytesrefs", "bytes.set": "Pbytessets",
    "isint": "Pisint", "isint_variant": "Pisint", "isout": "Pisout",
    "checkbound": "Pcheckbound", "opaque": "Popaque", "poll": "Ppoll",
    "atomic_load": "Patomic_load", "atomic_fetch_add": "Patomic_fetch_add",
    "bswap16": "Pbswap16", "int_as_pointer": "Pint_as_pointer", "dls_get": "Pdls_get",
}


def canonical_primitive(head):
    if head in PRIMITIVE_NAMES:
        return PRIMITIVE_NAMES[head]
    if head in ("field_int", "field_imm", "field_mut"):
        return "Pfield"
    if head.startswith("setfield_"):
        return "Psetfield_computed" if head.endswith("_computed") else "Psetfield"
    if head.startswith("setfloatfield"):
        return "Psetfloatfield"
    if re.fullmatch(r"-?\d+\+", head):
        return "Poffsetint"
    if head.startswith("+:="):
        return "Poffsetref"
    match = re.fullmatch(r"([a-z.]+)(?:\[(?:gen|addr|int|float)\])?", head)
    if match:
        base = match.group(1)
        array = {"makearray": "Pmakearray", "makearray_imm": "Pmakearray",
                 "duparray": "Pduparray", "duparray_imm": "Pduparray",
                 "array.length": "Parraylength", "array.unsafe_get": "Parrayrefu",
                 "array.unsafe_set": "Parraysetu", "array.get": "Parrayrefs",
                 "array.set": "Parraysets"}
        if base in array:
            return array[base]
    if head.startswith("#") or head.startswith("caml"):
        return "Pccall"
    raise ParseError(f"unclassified Lambda primitive: {head!r}")


class ParseError(ValueError):
    pass


def lex(text):
    """Tokenize OCaml's `String.escaped` string literals and parentheses."""
    tokens, index = [], 0
    while index < len(text):
        if text[index].isspace():
            index += 1
            continue
        if text[index] == "[":
            tokens.append("[")
            if index + 1 < len(text) and text[index + 1] == "|":
                index += 1
            index += 1
            continue
        if text.startswith("|]", index):
            tokens.append("]")
            index += 2
            continue
        if text[index] in "()[]":
            tokens.append(text[index])
            index += 1
            continue
        if text[index] == '"':
            end, digits = index + 1, 0
            while end < len(text):
                if text[end] == "\\":
                    end += 2
                    if text[end - 1] in "0123456789":
                        digits = 2
                    elif text[end - 1] == "x":
                        digits = 2
                    if digits:
                        end, digits = end + digits, 0
                elif text[end] == '"':
                    end += 1
                    break
                else:
                    end += 1
            if end > len(text) or text[end - 1] != '"':
                raise ParseError("unterminated string")
            tokens.append(text[index:end])
            index = end
        else:
            end = index
            while end < len(text) and not text[end].isspace() and text[end] not in "()[]":
                end += 1
            tokens.append(text[index:end])
            index = end
    return tokens


class Bracket(list):
    pass


def parse(tokens):
    def read(index):
        if index >= len(tokens):
            raise ParseError("unexpected end of input")
        if tokens[index] in (")", "]"):
            raise ParseError("unexpected closing delimiter")
        if tokens[index] == "|":
            return read(index + 1)
        if tokens[index] not in ("(", "["):
            return tokens[index], index + 1
        opening = tokens[index]
        result, index = Bracket() if opening == "[" else [], index + 1
        closing = "]" if opening == "[" else ")"
        while index < len(tokens) and tokens[index] != closing:
            item, index = read(index)
            result.append(item)
        if index == len(tokens):
            raise ParseError("unclosed delimiter")
        return result, index + 1
    result, end = read(0)
    if end != len(tokens):
        raise ParseError("trailing tokens after Lambda expression")
    return result


def load_capture(path):
    text = path.read_text()
    marker = "program.code:\n"
    if marker not in text:
        raise ParseError("no program.code section")
    metadata, code = text.split(marker, 1)
    provenance = {}
    for line in metadata.splitlines():
        if ":" in line:
            key, value = line.split(":", 1)
            provenance[key.strip()] = value.strip()
    if provenance.get("format") != "melange-lambda-capture-v1":
        raise ParseError("unexpected capture format")
    return parse(lex(code)), provenance


def is_identifier(value):
    return isinstance(value, str) and bool(IDENT.fullmatch(re.sub(r"\[[^]]+\]$", "", value)))


class Inventory:
    def __init__(self):
        self.nodes = Counter()
        self.primitives = Counter()
        self.lambda_primitives = Counter()
        self.tags = Counter()
        self.tag_info = Counter()
        self.block_shapes = Counter()
        self.calls = Counter()
        self.arities = Counter()
        self.call_arities = Counter()
        self.switches = Counter()
        self.fields = Counter()
        self.tags_seen = Counter()
        self.effect_primitives = Counter()
        self.unknown = Counter()

    def count(self, form, **metadata):
        self.nodes[form] += 1
        for key, value in metadata.items():
            getattr(self, key)[str(value)] += 1

    def children(self, items):
        for item in items:
            self.expr(item)

    def expr(self, item):
        if isinstance(item, Bracket):
            self.count("Lconst", tags="structured-constant")
            return
        if isinstance(item, str):
            if is_identifier(item):
                mutable = item.startswith("*")
                self.count("Lmutvar" if mutable else "Lvar")
            elif NUMBER.fullmatch(item) or item in KINDS or (item.startswith('"') and item.endswith('"')) or (item.startswith("'") and item.endswith("'")):
                self.count("Lconst")
            else:
                raise ParseError(f"unknown atomic expression: {item!r}")
            return
        if not isinstance(item, list) or not item or not isinstance(item[0], str):
            raise ParseError(f"invalid expression: {item!r}")
        head, rest = item[0], item[1:]
        if head == "setglobal":
            self.count("Lprim", primitives="Psetglobal", lambda_primitives="Psetglobal")
            if len(rest) != 2 or (not is_identifier(rest[0]) and not rest[0].endswith("!")):
                raise ParseError("setglobal not in Lambda program position")
            self.expr(rest[1])
        elif head in ("switch", "switch*"):
            self.switch(rest)
        elif head == "stringswitch":
            self.string_switch(rest)
        elif head == "function":
            self.function(rest)
        elif head == "apply":
            args = self.attributes(rest)
            self.count("Lapply", calls="Lapply", call_arities=len(args) - 1)
            self.children(args)
        elif head in ("let", "letrec"):
            self.let(head == "letrec", rest)
        elif head == "catch":
            self.static(rest)
        elif head == "exit":
            self.count("Lstaticraise", calls="Lstaticraise", call_arities=len(rest) - 1)
            self.children(rest[1:])
        elif head == "try":
            if len(rest) < 3 or rest[1] != "with":
                raise ParseError("malformed try/with")
            self.count("Ltrywith")
            self.children([rest[0], rest[-1]])
        elif head == "if":
            self.fixed("Lifthenelse", rest, 3)
        elif head == "seq":
            if len(rest) < 2:
                raise ParseError("malformed sequence")
            self.nodes["Lsequence"] += len(rest) - 1
            self.children(rest)
        elif head == "while":
            self.fixed("Lwhile", rest, 2)
        elif head == "for":
            if len(rest) != 5 or not is_identifier(rest[0]) or rest[2] not in ("to", "downto"):
                raise ParseError("malformed Lfor")
            self.count("Lfor", switches=rest[2])
            self.children([rest[1], rest[3], rest[4]])
        elif head == "assign":
            self.fixed("Lassign", rest[1:], 1, identifier=rest)
        elif head == "ifused":
            self.fixed("Lifused", rest[1:], 1, identifier=rest)
        elif head.startswith("send"):
            self.send(head, rest)
        elif head in ("after", "before", "funct-body", "pseudo"):
            self.count("Levent")
            # Scoped locations are metadata in all but the final position.
            self.expr(rest[-1])
        else:
            self.primitive(item)

    def attributes(self, values, function=False):
        allowed = FUNCTION_ATTRIBUTES if function else APPLY_ATTRIBUTES
        result = []
        for index, item in enumerate(values):
            if isinstance(item, str) and item in KINDS:
                continue
            if isinstance(item, str) and (item in allowed or
                    re.fullmatch(r"unroll\(\d+\)|tailcall\((?:true|false)\)", item)):
                continue
            if isinstance(item, list) and item and item[0] in FUNCTION_ATTRIBUTES:
                continue
            result.append(item)
        return result

    def fixed(self, form, rest, count, identifier=None):
        if identifier is not None and (not identifier or not is_identifier(identifier[0])):
            raise ParseError(f"bad identifier in {form}")
        if len(rest) != count:
            raise ParseError(f"bad arity in {form}")
        self.count(form)
        self.children(rest)

    def function(self, rest):
        if len(rest) < 1:
            raise ParseError("function without body")
        params = rest[0]
        if isinstance(params, list) and not isinstance(params, Bracket) and all(is_identifier(param) for param in params):
            # Tupled printer puts all parameters in one nested list.
            for param in params:
                if not is_identifier(param):
                    raise ParseError("invalid tuple parameter")
            arity = len(params)
        else:
            arity = 0
            for item in rest[:-1]:
                if is_identifier(item):
                    arity += 1
                elif isinstance(item, Bracket) and len(item) == 1 and item[0] in ("int", "float", "nativeint", "int32", "int64"):
                    pass
                elif isinstance(item, str) and (item in FUNCTION_ATTRIBUTES or item in KINDS or
                        item in (":", "int", "float", "nativeint", "int32", "int64") or
                        re.fullmatch(r"unroll\(\d+\)", item)):
                    pass
                else:
                    raise ParseError(f"unexpected function attribute/parameter: {item!r}")
        self.count("Lfunction", arities=arity)
        self.expr(rest[-1])

    def let(self, recursive, rest):
        if len(rest) != 2 or not isinstance(rest[0], list):
            raise ParseError("malformed let")
        bindings, body = rest
        current, groups = [], []
        if recursive:
            groups = [bindings[i:i + 2] for i in range(0, len(bindings), 2)]
            if any(len(group) != 2 or not is_identifier(group[0]) or
                   not isinstance(group[1], list) or not group[1] or group[1][0] != "function"
                   for group in groups):
                raise ParseError("malformed letrec binding")
        else:
            current = bindings
            groups = []
            index = 0
            while index < len(current):
                if index + 2 >= len(current) or not is_identifier(current[index]) or not re.fullmatch(
                        r"=(?:a|o|mut)?(?:\[(?:int|float|nativeint|int32|int64)\])?", current[index + 1]):
                    raise ParseError(f"invalid let group at {current[index:]!r}")
                value_index = index + 2
                if value_index < len(current) and current[index + 1] == "=" and isinstance(current[value_index], Bracket) and len(current[value_index]) == 1 and re.fullmatch(r"(?:int|float|nativeint|int32|int64)", current[value_index][0]):
                    value_index += 1
                if value_index >= len(current):
                    raise ParseError("let binding without RHS")
                groups.append([current[index], current[index + 1], current[value_index]])
                index = value_index + 1
        for group in groups:
            if recursive:
                self.count("Lletrec")
                self.expr(group[1])
            else:
                # `name =a rhs` and `name = rhs`; `=mut` identifies Lmutlet.
                position = next((i for i, value in enumerate(group)
                                 if isinstance(value, str) and re.fullmatch(r"=(?:a|o|mut)?(?:\[(?:int|float|nativeint|int32|int64)\])?", value)), None)
                if position != 1 or len(group) != 3 or not is_identifier(group[0]):
                    raise ParseError(f"malformed flattened let binding: {group!r}")
                self.count("Lmutlet" if group[1] == "=mut" else "Llet")
                self.expr(group[2])
        self.expr(body)

    def static(self, rest):
        # `(catch body with (n [id kind...]) handler)`. There must be exactly
        # one middle annotation list and one final body.
        if len(rest) < 4 or rest[1] != "with" or not isinstance(rest[2], list):
            raise ParseError("malformed static catch")
        self.count("Lstaticcatch")
        self.children([rest[0], rest[-1]])

    def switch(self, rest):
        if not rest:
            raise ParseError("switch missing scrutinee")
        self.count("Lswitch")
        self.expr(rest[0])
        index = 1
        while index < len(rest):
            if index + 3 < len(rest) and rest[index] == "case" and rest[index + 1] in ("int", "tag") and re.fullmatch(r"-?\d+:", rest[index + 2]):
                self.switches[rest[index + 1]] += 1
                self.expr(rest[index + 3])
                index += 4
            elif index + 1 < len(rest) and rest[index] == "default:":
                self.switches["default"] += 1
                self.expr(rest[index + 1])
                index += 2
            else:
                raise ParseError(f"unknown switch metadata at {rest[index:]!r}")

    def string_switch(self, rest):
        if not rest:
            raise ParseError("stringswitch missing scrutinee")
        self.count("Lstringswitch")
        self.expr(rest[0])
        index = 1
        while index < len(rest):
            if rest[index] == "case":
                if index + 2 >= len(rest) or not rest[index + 1].startswith("\""):
                    raise ParseError("malformed string label")
                colon = 1 if rest[index + 2] == ":" else 0
                if index + 2 + colon >= len(rest):
                    raise ParseError("string case missing action")
                self.switches["string-case"] += 1
                self.expr(rest[index + 2 + colon])
                index += 3 + colon
            elif isinstance(rest[index], str) and rest[index].startswith("default:"):
                self.switches["string-default"] += 1
                self.expr(rest[index + 1])
                index += 2
            else:
                raise ParseError(f"unknown stringswitch metadata at {rest[index:]!r}")

    def send(self, head, rest):
        if len(rest) < 2:
            raise ParseError("malformed send")
        self.count("Lsend", calls="Lsend", call_arities=len(rest) - 2)
        self.children(rest)

    @staticmethod
    def shape(value):
        """Parse Printlambda's `(int,float,*)` list, never as a Lambda child."""
        if (isinstance(value, list) and not isinstance(value, Bracket) and
                len(value) == 1 and isinstance(value[0], str)):
            fields = value[0].split(",")
            if all(field in {"*", "int", "float", "nativeint", "int32", "int64"} for field in fields):
                return ",".join(fields)
        return None

    @staticmethod
    def field_index(values):
        """Consume `:NAME/N`, including `:[]/N` and `:[||]/N` spellings."""
        if not values or not isinstance(values[-1], str):
            raise ParseError(f"field access missing index: {values!r}")
        matched = re.search(r"/(\d+)$", values[-1])
        if not matched:
            raise ParseError(f"field access missing index: {values!r}")
        descriptor = values[:-1]
        if descriptor:
            if descriptor[0] != ":":
                raise ParseError(f"malformed field metadata: {values!r}")
            if not all(value == ":" or (isinstance(value, list) and
                       all(isinstance(part, str) for part in value)) for value in descriptor):
                raise ParseError(f"malformed field metadata: {values!r}")
        elif not values[-1].startswith(":"):
            raise ParseError(f"malformed field descriptor: {values!r}")
        return matched.group(1)

    def primitive(self, item):
        head, rest = item[0], item[1:]
        self.count("Lprim", primitives=head, lambda_primitives=canonical_primitive(head))
        if head in ("getglobal", "global", "setglobal"):
            children = []
        elif head == "duprecord":
            if len(rest) != 3:
                raise ParseError(f"malformed duprecord: {item}")
            self.block_shapes[rest[0]] += 1
            children = rest[2:]
        elif head in ("makeblock", "makemutable"):
            if not rest or not isinstance(rest[0], str):
                raise ParseError("makeblock missing tag")
            matched = re.fullmatch(r"(\d+)(.*)", rest[0])
            if not matched:
                raise ParseError(f"makeblock malformed numeric tag: {rest[0]!r}")
            self.tags[matched.group(1)] += 1
            self.tag_info[matched.group(2) or "<default>"] += 1
            index = 1
            # Tag info such as [contents] can become a bracket token; field
            # declarations inside it are printer metadata, not expressions.
            if len(rest) > index and isinstance(rest[index], Bracket):
                if not all(isinstance(value, str) for value in rest[index]):
                    raise ParseError(f"invalid block tag metadata: {rest[index]!r}")
                self.tag_info["[" + ";".join(rest[index]) + "]"] += 1
                index += 1
            shape = self.shape(rest[index]) if len(rest) > index else None
            if shape is not None:
                self.block_shapes[shape] += 1
                index += 1
            children = rest[index:]
        elif head in ("makelazyblock", "makeforwardblock"):
            self.tags["Lazy_tag" if head == "makelazyblock" else "Forward_tag"] += 1
            children = rest
        elif head in ("makearray", "makearray_imm") and rest and isinstance(rest[0], Bracket):
            children = rest[1:]
        elif head.startswith("field_") or head == "field_computed":
            self.fields[head] += 1
            if head != "field_computed":
                self.fields["index=" + self.field_index(rest[:-1])] += 1
                children = rest[-1:]
            else:
                children = rest
        elif head.startswith("setfield_") or head.startswith("setfloatfield"):
            self.fields[head] += 1
            children = rest if head.endswith("_computed") else rest[1:]
            if not head.endswith("_computed") and (not rest or not re.fullmatch(r"\d+", rest[0])):
                raise ParseError(f"field setter missing index: {item}")
            if not head.endswith("_computed"):
                self.fields["index=" + rest[0]] += 1
        elif head == "floatfield":
            self.fields[head] += 1
            if not rest or not re.fullmatch(r"\d+", rest[0]):
                raise ParseError("floatfield missing index")
            children = rest[1:]
        elif head.startswith(("string_load_", "bytes_load_", "bigstring_load_")):
            # The index format is metadata; the next two terms are expressions.
            if len(rest) < 3 or not re.match(r"\d+", rest[0]):
                raise ParseError("indexed load missing format")
            children = rest[1:]
        elif head.startswith(("string_set_", "bytes_set_", "bigstring_set_")):
            if len(rest) < 4 or not re.match(r"\d+", rest[0]):
                raise ParseError("indexed store missing format")
            children = rest[1:]
        else:
            children = rest
        if head in ("perform", "resume", "reperform", "runstack"):
            self.effect_primitives[head] += 1
        self.children(children)


def inventory_file(path, root="."):
    code, metadata = load_capture(Path(path))
    visitor = Inventory()
    visitor.expr(code)
    counts = {name: visitor.nodes[name] for name in FORMS}
    def rows(counter):
        return [{"name": key, "count": value} for key, value in sorted(counter.items())]
    return {
        "source": str(path),
        "frontier": "Translmod -> Lambda_simplif -> melange_wasm_capture",
        "capture": {"format": metadata.get("format"), "unit": metadata.get("program.module_ident"),
                    "compiler_path": Path(path).as_posix()},
        "statuses": {"parsed": True, "kind": "lambda-inventory"},
        "node_counts": counts,
        "primitive_counts": dict(sorted(visitor.primitives.items())),
        "lambda_primitive_counts": dict(sorted(visitor.lambda_primitives.items())),
        "effect_primitives": dict(sorted(visitor.effect_primitives.items())),
        "all22": [{"constructor": form, "count": counts[form]} for form in FORMS],
        "observed_constructor_count": sum(counts.values()),
        "zero_observation_forms": [form for form in FORMS if counts[form] == 0],
        "primitives": rows(visitor.primitives),
        "lambda_primitives": rows(visitor.lambda_primitives),
        "block_tags": rows(visitor.tags),
        "block_tag_info": rows(visitor.tag_info),
        "block_shapes": rows(visitor.block_shapes),
        "field_accesses": rows(visitor.fields),
        "calls": rows(visitor.calls),
        "function_arities": rows(visitor.arities),
        "call_argument_counts": rows(visitor.call_arities),
        "switch_cases": rows(visitor.switches),
        "effect_primitive_sites": rows(visitor.effect_primitives),
        "notes": ["Counts are real simplified Lambda IR nodes, not source-token counts.",
                  "Printlambda spellings that overload primitive constructors are marked ambiguous, not guessed."],
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("paths", nargs="+")
    parser.add_argument("--root", default=".")
    args = parser.parse_args()
    failures = 0
    for name in args.paths:
        try:
            record = inventory_file(name, args.root)
            print(json.dumps(record, sort_keys=True))
        except (OSError, ParseError, IndexError, TypeError) as error:
            failures += 1
            print(json.dumps({"source": name, "statuses": {"passed": False, "kind": "inventory-error"}, "error": str(error)}, sort_keys=True))
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
