#!/usr/bin/env python3
"""Generate bounded typed OCaml and an independent arithmetic source oracle.

No byte parser, Obj, Marshal, external declaration or wide IO enters the model.
Every value remains in a bounded integer or string fragment of the language.
"""
import argparse
import json
from pathlib import Path
import random

class Generator:
  def __init__(self, seed): self.rng, self.counter = random.Random(seed), 0
  def integer(self, depth):
    if depth <= 0 or self.rng.random() < .32:
      value = self.rng.randint(-18, 18)
      return str(value), value
    if self.rng.random() < .3:
      condition, truth = self.boolean(depth-1)
      left, left_value = self.integer(depth-1)
      right, right_value = self.integer(depth-1)
      return f"(if {condition} then {left} else {right})", left_value if truth else right_value
    self.counter += 1
    name = f"v{self.counter}"
    left, left_value = self.integer(depth-1)
    right, right_value = self.integer(depth-1)
    return f"(let {name} = {left} in let alias = {name} in {right} + alias)", left_value + right_value
  def boolean(self, depth):
    left, left_value = self.integer(depth)
    right, right_value = self.integer(depth)
    op = self.rng.choice(["<", "<=", ">", ">=", "="])
    source = f"({left} {op} {right})"
    truth = {"<":left_value < right_value, "<=":left_value <= right_value,
              ">":left_value > right_value, ">=":left_value >= right_value,
              "=":left_value == right_value}[op]
    if depth > 0 and self.rng.random() < .3:
      right, truth_right = self.boolean(depth-1)
      return f"({source} && {right})", truth and truth_right
    return source, truth
  def case(self, index):
    items = [self.integer(3) for _ in range(index % 8 + 2)]
    source = "\n".join([
      f"type generated_record_{index} = {{ value : int; label : string }}",
      "let rec sum xs = match xs with [] -> 0 | x :: rest -> x + sum rest",
      f"let generated_{index} = {{ value = {items[0][0]}; label = \"generated\" }}",
      "let values = [" + ";".join(source for source,_ in items) + "]",
      f"let trace = sum values + generated_{index}.value + String.length generated_{index}.label", ""])
    return {"source":source, "trace":sum(value for _,value in items)+items[0][1]+len("generated")}

def generate(seed, count):
  return {f"random_{index}": {**Generator(seed+index).case(index), "seed": seed+index} for index in range(count)}

def main():
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument("--seed", type=int, default=20270101)
  parser.add_argument("--cases", type=int, default=8)
  args = parser.parse_args()
  if args.cases < 0: parser.error("--cases must not be negative")
  for name, case in generate(args.seed,args.cases).items():
    print(json.dumps({"name":name, **case, "typed":True,"raw_bytes":False,
      "source_sha256":__import__('hashlib').sha256(case["source"].encode()).hexdigest()}, sort_keys=True))
if __name__ == "__main__": main()
