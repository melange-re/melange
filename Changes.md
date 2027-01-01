Unreleased
----------

- Build Melange without requiring `awk` or `sed`
  ([#2163](https://github.com/melange-re/melange/issues/2163)).

- compiler: emit `===` and `!==` for equality checks against constant
  constructors and option literals such as `[]`, `Red` and `Some "ruby"`
  ([#2203](https://github.com/melange-re/melange/issues/2203)).

- Fold boolean comparisons with known results and emit direct comparisons
  for expressions such as `compare x y < 0` on booleans
  ([#2463](https://github.com/melange-re/melange/pull/2463)).

- Keep JavaScript externals in their defining module when inlining could
  lose a local binding or capture one in the caller
  ([#2005](https://github.com/melange-re/melange/pull/2005),
  [#2007](https://github.com/melange-re/melange/pull/2007),
  [#2411](https://github.com/melange-re/melange/pull/2411),
  [#2412](https://github.com/melange-re/melange/pull/2412)).

- Allow ESM bundlers to remove `CamlinternalFormat` from programs using
  `Fun`, `Domain`, `Hashtbl`, `Printexc.to_string` or `Dynarray` by building
  their exception messages without `Printf`.
  ([#2195](https://github.com/melange-re/melange/pull/2195))

- BREAKING(Belt): rename the `Belt` compilation units so that `Belt.X` is an
  alias of `Belt__X` (e.g. `Belt__Belt_Array` is now `Belt__Array`). Type errors
  now print `Belt.MutableStack.t` instead of `Belt__Belt_MutableStack.t`.
  Compiled artifacts (`.cmi`, `.cmj`) and generated JavaScript file names for
  `melange.belt` change, for example `melange.belt/belt_Array.js` is now
  `melange.belt/array.js`; rebuild dependent code. Source code is unaffected
  ([#1154](https://github.com/melange-re/melange/issues/1154))

- BREAKING(runtime): rename the `Js` compilation units so that `Js.X` is an
  alias of `Js__X` (e.g. `Js__Js_date` is now `Js__Date`). Type errors now print
  `Js.Date.t` instead of `Js.Date.t = Js__Js_date.t`. Compiled artifacts
  (`.cmi`, `.cmj`) and generated JavaScript file names for the `melange.js`
  runtime change, for example `melange.js/js_exn.js` is now
  `melange.js/exn.js`, and `Js.Exn.Error` is now named `Js.Exn.Error` instead
  of `Js__Js_exn.Error`; rebuild dependent code
  ([#1154](https://github.com/melange-re/melange/issues/1154))

- PPX: reject invalid JavaScript globals and scope roots in external
  declarations and allow arbitrary property names on modules and receivers
  ([#2208](https://github.com/melange-re/melange/pull/2208),
  [#2210](https://github.com/melange-re/melange/pull/2210)).

- compiler: preserve eager argument evaluation during inlining and keep
  each operand's effects and result together when generating JavaScript
  statements
  ([#2141](https://github.com/melange-re/melange/pull/2141),
  [#2142](https://github.com/melange-re/melange/pull/2142)).

- compiler: preserve effects and exceptions when negating raw JavaScript
  objects. In `[@mel.as]` JSON arguments, restrict unary minus to primitive
  literals and their negations
  ([#2405](https://github.com/melange-re/melange/pull/2405),
  [#2406](https://github.com/melange-re/melange/pull/2406)).

- Preserve the receiver and argument count when embedded JavaScript
  reads `this` or `arguments` in an OCaml function
  ([#2476](https://github.com/melange-re/melange/pull/2476),
  [#2478](https://github.com/melange-re/melange/pull/2478),
  [#2491](https://github.com/melange-re/melange/pull/2491)).

- compiler: preserve JavaScript `this` when one branch calls a method
  directly and another calls it as a standalone function
  ([#2388](https://github.com/melange-re/melange/pull/2388),
  [#2390](https://github.com/melange-re/melange/pull/2390)).

- compiler: initialize recursive arrays before their elements or earlier
  members of the recursive group refer to them
  ([#2399](https://github.com/melange-re/melange/pull/2399),
  [#2400](https://github.com/melange-re/melange/pull/2400)).

- compiler: preserve recursive record layouts and cycles when initializers
  contain effects, local bindings, nested options or record updates,
  including updates to fields with numeric names
  ([#2171](https://github.com/melange-re/melange/pull/2171),
  [#2175](https://github.com/melange-re/melange/pull/2175),
  [#2383](https://github.com/melange-re/melange/pull/2383),
  [#2385](https://github.com/melange-re/melange/pull/2385)).

- compiler: evaluate polymorphic variant arguments and optional getters
  once in JavaScript calls and object construction
  ([#2170](https://github.com/melange-re/melange/pull/2170),
  [#2176](https://github.com/melange-re/melange/pull/2176)).

- compiler: preserve values captured before mutation in tuples, records,
  variants, closures and inlined function arguments
  ([#2168](https://github.com/melange-re/melange/pull/2168),
  [#2172](https://github.com/melange-re/melange/pull/2172)).

- compiler: preserve module initialization when only an inline constant is used
  ([#2341](https://github.com/melange-re/melange/pull/2341),
  [#2346](https://github.com/melange-re/melange/pull/2346)).

- compiler: capture record-pattern fields before mutating guards and branch
  bodies, including inline records and extensible variants
  ([#2362](https://github.com/melange-re/melange/pull/2362),
  [#2363](https://github.com/melange-re/melange/pull/2363)).

- compiler: report embedded JavaScript diagnostics at their original source
  positions, accounting for Unicode, escapes and line endings
  ([#2355](https://github.com/melange-re/melange/pull/2355),
  [#2356](https://github.com/melange-re/melange/pull/2356)).

- compiler: preserve option boxing and unwrapping for constructors represented
  by JavaScript `undefined`, including constants and nested options
  ([#2161](https://github.com/melange-re/melange/pull/2161),
  [#2162](https://github.com/melange-re/melange/pull/2162)).

- compiler: compile nested conditional branches once and keep raw JavaScript
  statements out of ternary expressions
  ([#2347](https://github.com/melange-re/melange/pull/2347),
  [#2348](https://github.com/melange-re/melange/pull/2348)).

- runtime: distinguish missing entries from stored `undefined` values in
  `Js.Array`, `Js.Map` and `Js.WeakMap`
  ([#2169](https://github.com/melange-re/melange/pull/2169),
  [#2174](https://github.com/melange-re/melange/pull/2174)).

- runtime: compare native JavaScript errors by name, message, cause and
  enumerable fields, and distinguish symbols, arrays, dates and plain objects
  in structural equality
  ([#2076](https://github.com/melange-re/melange/pull/2076),
  [#2083](https://github.com/melange-re/melange/pull/2083)).

- compiler: simplify redundant `typeof` checks next to strict comparisons
  with literals on the same local variable
  ([#2088](https://github.com/melange-re/melange/pull/2088),
  [#2095](https://github.com/melange-re/melange/pull/2095)).

- compiler: check inline constants against their declared types and preserve
  type annotations and coercions on inlined bindings
  ([#2329](https://github.com/melange-re/melange/pull/2329),
  [#2330](https://github.com/melange-re/melange/pull/2330)).

- compiler: reject function aliases in constructor externals after type expansion,
  while preserving zero-argument constructor values with abstract result types
  ([#2072](https://github.com/melange-re/melange/pull/2072),
  [#2284](https://github.com/melange-re/melange/pull/2284)).

- compiler: prevent imports, module bindings and loop bounds from shadowing
  dotted JavaScript globals used by externals
  ([#2009](https://github.com/melange-re/melange/pull/2009),
  [#2369](https://github.com/melange-re/melange/pull/2369),
  [#2370](https://github.com/melange-re/melange/pull/2370)).

- compiler: collect recursive-binding dependencies without scanning the entire
  group for each binding
  ([#2152](https://github.com/melange-re/melange/pull/2152)).

- compiler: preserve exceptions raised while evaluating arguments to inlined
  functions, including bounds checks on unused arguments
  ([#2373](https://github.com/melange-re/melange/pull/2373),
  [#2374](https://github.com/melange-re/melange/pull/2374)).

- compiler: preserve NaN semantics when negating floating-point and
  JavaScript comparisons
  ([#2034](https://github.com/melange-re/melange/pull/2034),
  [#2035](https://github.com/melange-re/melange/pull/2035)).

- compiler: preserve signed zero in floating-point subtraction and negation
  and keep adjacent minus signs from printing as a decrement
  ([#2263](https://github.com/melange-re/melange/pull/2263),
  [#2266](https://github.com/melange-re/melange/pull/2266)).

- compiler: freshen static-exit labels when inlining functions and functors
  so each copy keeps its own pattern-match handlers
  ([#2243](https://github.com/melange-re/melange/pull/2243),
  [#2249](https://github.com/melange-re/melange/pull/2249)).

- compiler: preserve record field layouts and constructor representations
  when merging switch arms and conditional branches
  ([#2237](https://github.com/melange-re/melange/pull/2237),
  [#2238](https://github.com/melange-re/melange/pull/2238)).

- compiler: eliminate unused updates of freshly constructed large records
  while preserving calls that compute field values
  ([#2048](https://github.com/melange-re/melange/pull/2048),
  [#2049](https://github.com/melange-re/melange/pull/2049)).

- feat(compiler): emit native JavaScript spread (`...args`) for dynamic
  `[@@mel.variadic]` calls and constructors. This preserves the receiver,
  looks up the method before evaluating arguments and uses the array iterator
  ([#2090](https://github.com/melange-re/melange/pull/2090),
  [#2094](https://github.com/melange-re/melange/pull/2094)).

- compiler: retain static imports when `Js.import` references the same
  module first, while keeping dynamic-only imports lazy
  ([#2116](https://github.com/melange-re/melange/pull/2116),
  [#2117](https://github.com/melange-re/melange/pull/2117)).

- runtime: include exception payload fields named `name`, `message`, `stack`
  or `cause` in structural equality and hashing
  ([#2091](https://github.com/melange-re/melange/pull/2091),
  [#2093](https://github.com/melange-re/melange/pull/2093)).

- runtime: make hash-table lookups independent of object field insertion
  order. Hash values can change for objects, dates and arrays with extra
  fields
  ([#2398](https://github.com/melange-re/melange/pull/2398),
  [#2403](https://github.com/melange-re/melange/pull/2403)).

- runtime: respect the total traversal limit in `Hashtbl.hash_param` so
  hashing cyclic values terminates. Hashes can change for keys that
  exceed the limit
  ([#2401](https://github.com/melange-re/melange/pull/2401),
  [#2402](https://github.com/melange-re/melange/pull/2402)).

- runtime: handle JavaScript `null` in polymorphic hashing, including
  inside records and arrays
  ([#2395](https://github.com/melange-re/melange/pull/2395),
  [#2397](https://github.com/melange-re/melange/pull/2397)).

- compiler: preserve the timing of side effects when partially applying
  wrappers around imported functions
  ([#2315](https://github.com/melange-re/melange/pull/2315),
  [#2316](https://github.com/melange-re/melange/pull/2316)).

- compiler: simplify negations of compound equality checks while preserving
  short-circuit evaluation
  ([#2077](https://github.com/melange-re/melange/pull/2077),
  [#2082](https://github.com/melange-re/melange/pull/2082)).

- PPX: prevent local `Js` and `Obj` modules from intercepting the runtime
  helpers generated by `[@mel.open]`
  ([#2149](https://github.com/melange-re/melange/pull/2149),
  [#2151](https://github.com/melange-re/melange/pull/2151)).

- compiler: retain source locations when reporting malformed string escapes
  and other source parsing errors
  ([#2226](https://github.com/melange-re/melange/pull/2226),
  [#2227](https://github.com/melange-re/melange/pull/2227)).

- PPX: keep `.` and `..` module externals relative to their defining modules
  ([#2364](https://github.com/melange-re/melange/pull/2364),
  [#2360](https://github.com/melange-re/melange/pull/2360)).

- Fix `Obj.Extension_constructor.of_val` raising `Invalid_argument` on
  extensible variants and exceptions. `name` now returns the constructor's
  short name, and `id` distinguishes constructors that share a name.
  This also fixes `Type.Id.uid` for freshly created type identifiers
  ([#2454](https://github.com/melange-re/melange/pull/2454),
  [#2455](https://github.com/melange-re/melange/pull/2455)).

- Fix `Bool.logand`, `Bool.logor` and `Bool.logxor` returning the numbers
  `0` and `1` in place of JavaScript booleans
  ([#2462](https://github.com/melange-re/melange/pull/2462)).

- stdlib: inline `Option.map`, `bind`, `join`, `value`, `fold` and `iter`
  when cross-module optimization is enabled
  ([#2133](https://github.com/melange-re/melange/pull/2133),
  [#2134](https://github.com/melange-re/melange/pull/2134)).

- runtime: raise immediately when forcing an uninitialized recursive module's
  lazy value, before subsequent effects
  ([#2317](https://github.com/melange-re/melange/pull/2317),
  [#2318](https://github.com/melange-re/melange/pull/2318)).

- compiler: remove redundant checks for `None` when matching option
  fields against literals
  ([#2064](https://github.com/melange-re/melange/pull/2064),
  [#2065](https://github.com/melange-re/melange/pull/2065)).

- compiler: replace stale function and parameter metadata during repeated collection
  ([#2042](https://github.com/melange-re/melange/pull/2042),
  [#2043](https://github.com/melange-re/melange/pull/2043)).

- compiler: capture mutable function values before creating arity wrappers
  ([#2282](https://github.com/melange-re/melange/pull/2282),
  [#2283](https://github.com/melange-re/melange/pull/2283)).

- compiler: remove redundant nullish checks around strict literal comparisons
  ([#2129](https://github.com/melange-re/melange/pull/2129),
  [#2130](https://github.com/melange-re/melange/pull/2130)).

- compiler: preserve mutable nullable-conversion bindings after inlining
  ([#2278](https://github.com/melange-re/melange/pull/2278),
  [#2279](https://github.com/melange-re/melange/pull/2279)).

- PPX: report located errors for erased unit receivers, indices and values
  in property and index externals instead of crashing
  ([#2221](https://github.com/melange-re/melange/pull/2221),
  [#2225](https://github.com/melange-re/melange/pull/2225)).

- compiler: omit the type check in mixed variant switches when ordinary
  constructors share a default branch
  ([#2066](https://github.com/melange-re/melange/pull/2066),
  [#2067](https://github.com/melange-re/melange/pull/2067)).

- compiler: preserve results when folding grouped switch cases
  ([#2308](https://github.com/melange-re/melange/pull/2308),
  [#2311](https://github.com/melange-re/melange/pull/2311)).

- compiler: fold physical equality and inequality between float literals
  ([#2062](https://github.com/melange-re/melange/pull/2062),
  [#2063](https://github.com/melange-re/melange/pull/2063)).

- compiler: preserve object identity of allocating constant arguments during inlining
  ([#2307](https://github.com/melange-re/melange/pull/2307),
  [#2310](https://github.com/melange-re/melange/pull/2310)).

- compiler: preserve total comparison semantics when comparing with zero,
  including NaN nested in structural values
  ([#2241](https://github.com/melange-re/melange/pull/2241),
  [#2247](https://github.com/melange-re/melange/pull/2247)).

- compiler: reuse known non-nesting Some payloads through inlined helpers
  and refresh payload facts after simplification
  ([#2357](https://github.com/melange-re/melange/pull/2357),
  [#2358](https://github.com/melange-re/melange/pull/2358)).

- compiler: keep declarations introduced by nested JS inlining
  ([#2337](https://github.com/melange-re/melange/pull/2337),
  [#2342](https://github.com/melange-re/melange/pull/2342))

- compiler: preserve effects in raw JavaScript computed property keys
  ([#2339](https://github.com/melange-re/melange/pull/2339),
  [#2344](https://github.com/melange-re/melange/pull/2344))

- compiler: preserve payload effects when folding option presence checks
  ([#2340](https://github.com/melange-re/melange/pull/2340),
  [#2345](https://github.com/melange-re/melange/pull/2345))

- compiler: preserve recursive forwarders until their callees are initialized
  ([#2338](https://github.com/melange-re/melange/pull/2338),
  [#2343](https://github.com/melange-re/melange/pull/2343))

- compiler: keep for-loop variables scoped to each iteration when evaluating
  bounds requires statements, preserving closure captures
  ([#2244](https://github.com/melange-re/melange/pull/2244),
  [#2250](https://github.com/melange-re/melange/pull/2250))

- compiler: prevent local bindings and generated loop temporaries from
  shadowing JavaScript globals and raw-code identifiers, including escaped
  names, dotted paths and suffixed names
  ([#2242](https://github.com/melange-re/melange/pull/2242),
  [#2248](https://github.com/melange-re/melange/pull/2248)).

- compiler: normalize integer remainder to signed int32, avoiding negative
  zero in `int` and `Int32` results while preserving float remainder
  ([#2246](https://github.com/melange-re/melange/pull/2246),
  [#2252](https://github.com/melange-re/melange/pull/2252))

- compiler: preserve operand calls and exceptions when simplifying `typeof`
  of arrays and lengths
  ([#2245](https://github.com/melange-re/melange/pull/2245),
  [#2251](https://github.com/melange-re/melange/pull/2251))

- compiler: simplify Boolean-returning variant matches to equality comparisons
  ([#2070](https://github.com/melange-re/melange/pull/2070),
  [#2075](https://github.com/melange-re/melange/pull/2075))

- compiler: allow cross-module inlining of closed exception handlers
  ([#2135](https://github.com/melange-re/melange/pull/2135),
  [#2136](https://github.com/melange-re/melange/pull/2136))

- compiler: protect raw JavaScript literals containing comments from
  consuming surrounding generated syntax
  ([#2220](https://github.com/melange-re/melange/pull/2220),
  [#2224](https://github.com/melange-re/melange/pull/2224))

- compiler: parenthesize `typeof` results used as JavaScript property or
  method receivers
  ([#2219](https://github.com/melange-re/melange/pull/2219),
  [#2223](https://github.com/melange-re/melange/pull/2223))

- compiler: parenthesize sequence expressions in for-loop initializers
  ([#2264](https://github.com/melange-re/melange/pull/2264),
   [#2265](https://github.com/melange-re/melange/pull/2265))

- compiler: rename local assignment targets during cross-module inlining and
  preserve copied mutable bindings and reads
  ([#2261](https://github.com/melange-re/melange/pull/2261),
  [#2274](https://github.com/melange-re/melange/pull/2274))

- compiler: evaluate nonconstant for-loop bounds once before iteration,
  preserving snapshots of mutable references and foreign bindings
  ([#2218](https://github.com/melange-re/melange/pull/2218),
  [#2222](https://github.com/melange-re/melange/pull/2222))

- compiler: preserve `mel.as` runtime representations when folding variant
  comparisons, arithmetic and matches
  ([#2056](https://github.com/melange-re/melange/pull/2056),
  [#2057](https://github.com/melange-re/melange/pull/2057))

- compiler: load CMJ metadata from hidden include paths, preserving cross-module
  arity information and optimization without exposing hidden modules
  ([#2209](https://github.com/melange-re/melange/pull/2209)).

- PPX: report located errors for out-of-range `[@@mel.inline]` integers in
  implementations and interfaces instead of crashing
  ([#2204](https://github.com/melange-re/melange/pull/2204),
  [#2205](https://github.com/melange-re/melange/pull/2205)).

- runtime: decode native-endian string integers directly from character codes,
  without copying the source, and provide the unchecked string integer primitives
  ([#2178](https://github.com/melange-re/melange/pull/2178)).

- runtime: preserve the sign of negative zero in `string_of_float`,
  `Float.to_string`, and decimal `Printf` / `Format` conversions
  ([#2167](https://github.com/melange-re/melange/issues/2167),
  [#2188](https://github.com/melange-re/melange/pull/2188),
  [#2189](https://github.com/melange-re/melange/pull/2189))

- compiler: distinguish JavaScript global names when comparing identifiers,
  preserving branches that return different globals such as `null` and `undefined`
  ([#2185](https://github.com/melange-re/melange/pull/2185),
  [#2186](https://github.com/melange-re/melange/pull/2186))

- runtime: respect the length argument to `output_substring` when the offset is
  nonzero ([#2193](https://github.com/melange-re/melange/issues/2193),
  [#2197](https://github.com/melange-re/melange/pull/2197),
  [#2199](https://github.com/melange-re/melange/pull/2199))

- compiler: preserve exceptions raised through `Fun.protect` and
  `Printexc.raise_with_backtrace`
  ([#2194](https://github.com/melange-re/melange/issues/2194),
  [#2198](https://github.com/melange-re/melange/pull/2198),
  [#2200](https://github.com/melange-re/melange/pull/2200))

- runtime: avoid copying the entire source in `String.sub`, fixing quadratic
  `String.split_on_char` performance on strings with many fields
  ([#2177](https://github.com/melange-re/melange/pull/2177))

- compiler: give each recursive binding its own dependency vector so independent
  recursive components remain separate
  ([#2150](https://github.com/melange-re/melange/pull/2150),
  [#2154](https://github.com/melange-re/melange/pull/2154))

- CLI: add `melobjinfo` to inspect implementation, runtime and JavaScript
  dependencies stored in `.cmj` files
  ([#1858](https://github.com/melange-re/melange/pull/1858))
- runtime: honor both offset and length when hashing substrings with
  `Digest.substring` and `Digest.subbytes`
  ([#2192](https://github.com/melange-re/melange/issues/2192),
  [#2196](https://github.com/melange-re/melange/pull/2196),
  [#2183](https://github.com/melange-re/melange/pull/2183)).
- compiler: warn when `--mel-cross-module-opt` cannot find a dependency's
  `.cmj` file ([#1857](https://github.com/melange-re/melange/pull/1857))
- Belt.List: avoid redundant length traversals in `reduceReverse` and
  `reduceReverse2` for long lists
  ([#1921](https://github.com/melange-re/melange/pull/1921),
  [#1924](https://github.com/melange-re/melange/pull/1924))
- compiler: resolve exception paths in the correct namespace
  ([#1996](https://github.com/melange-re/melange/pull/1996))
- Update OCaml Stdlib to OCaml 5.6
  ([#2015](https://github.com/melange-re/melange/pull/2015))
- runtime: fix 64-bit integer decoding in `Bytes` and `String` for both
  byte orders, as reproduced in
  [#2028](https://github.com/melange-re/melange/pull/2028)
- BREAKING(Js.Typed_array): require `map` and `mapi` callbacks to return
  the array's numeric element type
  ([#2139](https://github.com/melange-re/melange/pull/2139),
  [#2140](https://github.com/melange-re/melange/pull/2140))
- compiler: preserve byte-construction effects and exceptions when folding
  `Bytes.length`, including when its result is ignored
  ([#2058](https://github.com/melange-re/melange/pull/2058),
  [#2059](https://github.com/melange-re/melange/pull/2059))
- runtime: convert only the requested byte range in `Digest.subbytes`, avoiding
  a full-buffer conversion for each digest slice
  ([#2184](https://github.com/melange-re/melange/pull/2184)).
- compiler: preserve escaped OCaml export names in dynamic imports while
  keeping literal FFI names unchanged
  ([#2123](https://github.com/melange-re/melange/pull/2123),
  [#2124](https://github.com/melange-re/melange/pull/2124))
- compiler: preserve calls and exceptions when simplifying comparisons
  against null, undefined, and `None`
  ([#2052](https://github.com/melange-re/melange/pull/2052),
  [#2053](https://github.com/melange-re/melange/pull/2053))
- PPX: report an error for `[@@mel.get]` externals with an erased unit
  receiver instead of crashing the compiler
  ([#2036](https://github.com/melange-re/melange/pull/2036),
  [#2037](https://github.com/melange-re/melange/pull/2037))
- compiler: make constant float-to-int conversions agree with runtime
  conversions for overflow and nonfinite values
  ([#2125](https://github.com/melange-re/melange/pull/2125),
  [#2127](https://github.com/melange-re/melange/pull/2127))
- compiler: preserve floating-point boundaries and IEEE rounding instead
  of applying wrapping integer arithmetic during constant folding
  ([#2068](https://github.com/melange-re/melange/pull/2068),
  [#2071](https://github.com/melange-re/melange/pull/2071))
- compiler: preserve the original JavaScript exception value when
  rethrowing after inspection or aliasing
  ([#2054](https://github.com/melange-re/melange/pull/2054),
  [#2055](https://github.com/melange-re/melange/pull/2055))
- compiler: eliminate redundant wrapping and unwrapping of known `Some`
  values with immutable variable payloads
  ([#2038](https://github.com/melange-re/melange/pull/2038),
  [#2039](https://github.com/melange-re/melange/pull/2039))
- compiler: remove redundant presence checks for constant `Some` values
  ([#2040](https://github.com/melange-re/melange/pull/2040),
  [#2041](https://github.com/melange-re/melange/pull/2041))
- PPX: preserve warning 20 (`ignored-extra-argument`) in user arguments
  and callee expressions of uncurried calls
  ([#2156](https://github.com/melange-re/melange/pull/2156),
  [#2157](https://github.com/melange-re/melange/pull/2157))
- compiler: use Lambda analysis to infer function and callback arities and emit
  direct calls in more cases
  ([#2191](https://github.com/melange-re/melange/pull/2191))
- compiler: normalise fresh callbacks passed at known local call sites before
  their repeated use in loops and recursive functions, using shared runtime
  dispatchers without allocating callback adapters
  ([#2335](https://github.com/melange-re/melange/pull/2335))
- compiler: inline cross-module functor applications with closed arguments,
  including calls to functions from argument modules
  ([#2191](https://github.com/melange-re/melange/pull/2191))


7.0.1-55 2026-07-12
---------------

- fix: avoid relocating relative `mel.module` externals when inlining
  ([#1799](https://github.com/melange-re/melange/pull/1799),
  [#1800](https://github.com/melange-re/melange/pull/1800))


7.0.0-55 2026-06-21
---------------

- BREAKING(CLI): remove --modules, redundant to ocamldep
  ([#1744](https://github.com/melange-re/melange/pull/1744))
- fix: code generation for lazy rec forward references
  ([#1735](https://github.com/melange-re/melange/pull/1735))
- Support OCaml 5.5 ([#1724](https://github.com/melange-re/melange/pull/1724))
- Upgrade Stdlib to the OCaml 5.5 Stdlib
  ([#1739](https://github.com/melange-re/melange/pull/1739))
- feat: preserve safe cross-module simplifications in `.cmj` exports with
  `--cross-module-opt`
  ([#1737](https://github.com/melange-re/melange/pull/1737))
- feat: allow inlining direct primitive function calls with
  `--cross-module-opt`
  ([#1732](https://github.com/melange-re/melange/pull/1732),
  [#1750](https://github.com/melange-re/melange/pull/1750),
  [#1751](https://github.com/melange-re/melange/pull/1751))
- fix(CLI): fix `-warn` / `-warn-error` arguments not accepting 2 dash prefix
  ([#1738](https://github.com/melange-re/melange/pull/1738))
- code generation: emit object property shorthand for matching identifiers
  ([#1762](https://github.com/melange-re/melange/pull/1762))
- code generation: emit direct function calls instead of currying in the
  presence of local modules
  ([#1752](https://github.com/melange-re/melange/pull/1752),
  [#1755](https://github.com/melange-re/melange/pull/1755))

6.0.1-54 2025-11-29
---------------

- fix(core): catch file not found error when finding location snippet
  [#1673](https://github.com/melange-re/melange/pull/1673)
    - Fixes a regression introduced in
      [#1457](https://github.com/melange-re/melange/pull/1457) that broke
      builds in the Dune sandbox.
- `@mel.as`: support `[@mel.as {null,undefined,bool}]`
  ([#1670](https://github.com/melange-re/melange/pull/1670))
- fix(ffi): support uncurried `[@mel.new]` external definitions
  ([#1710](https://github.com/melange-re/melange/pull/1710))
- core: add `Bun` as a reserved JS keyword, to avoid shadowing the `Bun`
  variable ([#1711](https://github.com/melange-re/melange/pull/1711))

6.0.0-54 2025-11-08
---------------

- Support `Sys.opaque_identity` to turn off optimizations
  ([#1276](https://github.com/melange-re/melange/pull/1276))
- Upgrade the Melange JS parser to [Flow
  v0.266.0](https://github.com/facebook/flow/releases/tag/v0.266.0)
  ([#1380](https://github.com/melange-re/melange/pull/1380))
- Add `[@mel.spread]` in `external`s to spread polymorphic variants with
  payloads ([#1404](https://github.com/melange-re/melange/pull/1404))
- melange.ppx: improve the inference of `@mel.as` in polymorphic variant
  arguments to `external`s, allow to mix ints and strings in the different
  variant branches ([#1418](https://github.com/melange-re/melange/pull/1418))
- Fix code generation bug when assigning functions to variables
  ([#1429](https://github.com/melange-re/melange/pull/1429))
- Allow `@mel.int` polymorphic variants in `external`s to carry payload
  ([#1419](https://github.com/melange-re/melange/pull/1419))
- support null variants @mel.as in mixed @mel.unwrap
  ([#1442](https://github.com/melange-re/melange/pull/1442))
- `melc`: exit when `--modules` is passed instead of proceeding to compile
  ([#1478](https://github.com/melange-re/melange/pull/1478))
- Optimize file reading / writing in Melange
  ([#1457](https://github.com/melange-re/melange/pull/1457),
  [#1459](https://github.com/melange-re/melange/pull/1459))
- add `-cmi-file` for flag compatibility with upstream OCaml
  ([#1488]((https://github.com/melange-re/melange/pull/1488)))
- code generation: inline more binary operations
  ([#1526](https://github.com/melange-re/melange/pull/1526))
- code generation: fix wrong optimization related to option unnesting
  ([#1530](https://github.com/melange-re/melange/pull/1530))
- code generation: omit undefined argument on foo () unit application
  ([#1538](https://github.com/melange-re/melange/pull/1538))
- code generation: omit undefined trailing arguments when generating
  JavaScript, e.g. those that are optionally labeled don't become explicitly
  `undefined` in the JavaScript output
  ([#1564](https://github.com/melange-re/melange/pull/1564))
- BREAKING(runtime): consolidate functions in `Js.Date` to account for the recent
  improvement in code generation related to omitting trailing undefined
  arguments ([#1597](https://github.com/melange-re/melange/pull/1597))
- BREAKING(ppx): Remove `[@@deriving abstract]` in favor of:
    - `[@@deriving jsProperties]` derives a JS object creation function that
      can generate a JS object with optional keys (when using `[@mel.optiona]`)
    - `[@@deriving getSet]` derives getter / setter functions for the JS object
       derived by the underlying record.
    - `[@@deriving abstract]` had been deprecated since Melange 5 (in
      [#979](https://github.com/melange-re/melange/pull/979)), and has now been
      removed in [#1624](https://github.com/melange-re/melange/pull/1624)
- runtime: support more functions in `Stdlib.Float`
  ([#1625](https://github.com/melange-re/melange/pull/1625))
- Upgrade the Melange JS parser to [Flow
  v0.288.0](https://github.com/facebook/flow/releases/tag/v0.288.0)
  ([#1627](https://github.com/melange-re/melange/pull/1627))
- runtime: add more functions to `Js.Array` module
  ([#1635](https://github.com/melange-re/melange/pull/1635))
- core: update reserved keywords list to account for new browser additions
  ([#1644](https://github.com/melange-re/melange/pull/1644))
- ppx: disallow empty `%raw` expressions, which would cause syntax errors in
  code generation ([#1651](https://github.com/melange-re/melange/pull/1651))
- ppx: support all valid `Longident`s in string interpolation
  ([#1653](https://github.com/melange-re/melange/pull/1653))

5.1.0-53 2025-03-23
---------------

- Update JS reserved keywords
  ([#1338](https://github.com/melange-re/melange/pull/1338))
- Remove errors for `bs.*` and non-namespaced attributes
  ([#1348](https://github.com/melange-re/melange/pull/1348))
    - These attributes haven't been supported since Melange v4, and deprecated
      before that
    - erroring on e.g. attributes like `@as` prevents e.g. universal libraries
      that want to use PPXes supporting `@as` with native semantics.
- remove `@mel.splice` error
  ([#1350](https://github.com/melange-re/melange/pull/1350))
    - `@mel.splice` has been removed in earlier Melange versions and it has
      been producing errors for the last 2 versions. Since ecosystem libraries
      have been keeping up to date with Melange versions, after this change, it
      will be silently ignored.
- allow `@mel.as "constant"` and `@mel.this` to coexist -- marking the constant
  argument as the instance / self argument
  ([#1353](https://github.com/melange-re/melange/pull/1353))
- JS generation: improve indentation of `new` blocks
  ([#1360](https://github.com/melange-re/melange/pull/1360))
- JS generation: improve indentation of blocks with array/string/char accesses
  ([#1361](https://github.com/melange-re/melange/pull/1361))
- runtime: improve the runtime for exceptions / extensible variants to account
  for sharing extensions across contexts
  ([#1326](https://github.com/melange-re/melange/pull/1326))
    - This change moves the exception runtime from a global counter to a
      counter _per module_. This impacts calls to `Printexc.exn_slot_id` and
      `Printexc.exn_slot_name`, which would previously return the global
      identifier at exception creation, and will now return the module-local
      runtime identifier.
- build: fix Melange build on dune profiles other than `dev` / `release`
  ([#1365](https://github.com/melange-re/melange/pull/1365))
- core, runtime: optimize throwing errors in Melange, fix re-throwing
  regression and throwing JS values
  ([#1362](https://github.com/melange-re/melange/pull/1362))
- runtime: add `Js.Fetch` module with types for `fetch` in JS
  ([#1343](https://github.com/melange-re/melange/pull/1343))
- runtime: add `Js.ReadableStream` module to unify around its type in community
  libraries ([#1344](https://github.com/melange-re/melange/pull/1344))
- runtime: add `Js.WritableStream`
  ([#1367](https://github.com/melange-re/melange/pull/1367))

5.0.1-53 2025-02-23
---------------

- Fix `[@mel.send]` and `[@mel.this]` interaction in the presence of constant
  `[@mel.as ".."]` arguments
  ([#1328](https://github.com/melange-re/melange/pull/1328))
- Allow skipping over `[@mel.as ".."]` constant arguments in `[@mel.send]` in
  the absence of `@mel.this`
  ([#1328](https://github.com/melange-re/melange/pull/1328))
- core: fix missed function argument fusion optimization on OCaml versions 5.2
  and above, caused by [ocaml/ocaml#12236](https://github.com/ocaml/ocaml/pull/12236) generating
  multiple function nodes for `fun a -> fun b -> ...` in the Lambda IR. This
  issue, while partially fixed in Melange 5.0.0, didn't account for default
  arguments ([#1253](https://github.com/melange-re/melange/issues/1253),
  [#1334](https://github.com/melange-re/melange/issues/1334)).
- BREAKING(ppx): remove `@mel.send.pipe`
  ([#1349](https://github.com/melange-re/melange/pull/1349))
  - `@mel.send.pipe`, deprecated in Melange 5, is no longer needed as part of
    the melange attribute language, and can be replaced by the more versatile
    `@mel.send` combined with `@mel.this` to mark the "self" argument.

5.0.0-53 2025-02-09
---------------

- Make the `unprocessed` alert fatal by default
  ([#1135](https://github.com/melange-re/melange/pull/1135))
- support `-H` for hidden include dirs in OCaml 5.2
  ([#1137](https://github.com/melange-re/melange/pull/1137))
- support `[@mel.*]` attributes in uncurried externals
  ([#1140](https://github.com/melange-re/melange/pull/1140))
- add Worker types to `melange.dom`
  ([#1147](https://github.com/melange-re/melange/pull/1147))
- Add support for dynamic `import()`
  ([#1164](https://github.com/melange-re/melange/pull/1164))
- Fix code generation of custom `true` / `false` constructors
  ([#1175](https://github.com/melange-re/melange/pull/1175))
- Fix code generation of OCaml objects that refers to an init variable in scope
  ([#1183](https://github.com/melange-re/melange/pull/1183))
- Support `[@mel.as "string"]` in variant definitions
  ([#884](https://github.com/melange-re/melange/pull/884))
- BREAKING: remove `[@@deriving jsConverter]` for variant definitions
  ([#884](https://github.com/melange-re/melange/pull/884)). Use `[@mel.as
  "string here"]` instead.
- Support OCaml 5.3 ([#1168](https://github.com/melange-re/melange/pull/1168))
- Upgrade Stdlib to the OCaml 5.3 Stdlib
  ([#1182](https://github.com/melange-re/melange/pull/1182))
- Support `[@mel.tag "the_tag"]` in variant definitions
  ([#1189](https://github.com/melange-re/melange/pull/1189))
  - combined with `[@mel.as ..]` in variant definitions and inline record
    payloads, Melange can now express types for discriminated union object
    shapes.
- melange-ppx: don't silence warning 20 (`ignored-extra-argument`) for
  `%mel.raw` application
  ([#1166](https://github.com/melange-re/melange/pull/1166)).
  - This change reverts the behavior introduced in
    ([#915](https://github.com/melange-re/melange/pull/915)).
  - The new recommendation is to annotate `%mel.raw` functions or disable
    warning 20 at the project level.
- ppx,core: propagate internal FFI information via attributes instead of adding
  marshalled data in the native primitive name
  ([#1222](https://github.com/melange-re/melange/pull/1222))
- melange-ppx: allow `@mel.unwrap` polyvariants not to have a payload
  ([#1239](https://github.com/melange-re/melange/pull/1239))
- `melange.node`: fix `Buffer.fromString` and add
  `Buffer.fromStringWithEncoding`
  ([#1246](https://github.com/melange-re/melange/pull/1246))
- `melange.node`: bind to all supported Node.js `Buffer` encodings in
  `Node.Buffer` ([#1246](https://github.com/melange-re/melange/pull/1246))
- `melange.js`: Add `Js.FormData` with bindings to the
  [FormData](https://developer.mozilla.org/en-US/docs/Web/API/FormData) API
  ([#1153](https://github.com/melange-re/melange/pull/1153),
  [#1270](https://github.com/melange-re/melange/pull/1270),
  [#1281](https://github.com/melange-re/melange/pull/1281)
- `melange.js`: Add `Js.Blob` and `Js.File` with bindings to the
  [Blob](https://developer.mozilla.org/en-US/docs/Web/API/Blob) and
  [File](https://developer.mozilla.org/en-US/docs/Web/API/File) APIs
  ([#1218](https://github.com/melange-re/melange/pull/1218))
- `melange.js`: add `TypedArray` types at the toplevel in the `Js` module
  ([#1248](https://github.com/melange-re/melange/pull/1248))
- BREAKING: remove `--mel-g`
  ([#1234](https://github.com/melange-re/melange/pull/1234))
- runtime(`melange.js`): port `[@mel.send.pipe]` functions to `[@mel.send]`,
  taking advantage of the `@mel.send` + labeled argument improvement (see
  above) ([#1260](https://github.com/melange-re/melange/pull/1260),
  [#1264](https://github.com/melange-re/melange/pull/1264),
  [#1265](https://github.com/melange-re/melange/pull/1265),
  [#1266](https://github.com/melange-re/melange/pull/1266),
  [#1280](https://github.com/melange-re/melange/pull/1280),
  [#1278](https://github.com/melange-re/melange/pull/1278))
- core: fix a crash related to finding constructor names in pattern matching triggered by dune's earlier implementation of `(implicit_transitive_deps false)`
  ([#1238](https://github.com/melange-re/melange/pull/1238),
  [#1262](https://github.com/melange-re/melange/pull/1262))
- core: pre-compute the closure param map for functions inlined with
  `--mel-cross-module-opt`
  ([#1219](https://github.com/melange-re/melange/pull/1219))
- BREAKING: ppx: print the `deprecated` alert for `@@deriving abstract` at the
  declaration site rather than at (all) usages
  ([#1269](https://github.com/melange-re/melange/pull/1269))
- JS generation: prettify `for` loops
  ([#1275](https://github.com/melange-re/melange/pull/1275))
- JS generation: improve formatting for `throw` and `return` statements, JS
  objects ([#1286](https://github.com/melange-re/melange/pull/1286),
  [#1289](https://github.com/melange-re/melange/pull/1289))
- JS generation: improve formatting for empty return and continue statements
  ([#1288](https://github.com/melange-re/melange/pull/1288))
- JS generation: remove trailing spaces before commas in `export`
  ([#1287](https://github.com/melange-re/melange/pull/1287))
- JS generation: remove redundant switch cases branches
  ([#1295](https://github.com/melange-re/melange/pull/1295))
- JS generation: move space before comma inside `for` definition
  ([#1296](https://github.com/melange-re/melange/pull/1296))
- JS generation: add space before while loop condition
  ([#1297](https://github.com/melange-re/melange/pull/1297))
- JS generation: improve indentation of parenthesized blocks
  ([#1293](https://github.com/melange-re/melange/pull/1293))
- JS generation: add space after constructor comments
  ([#1294](https://github.com/melange-re/melange/pull/1294))
- JS generation: improve identation of `switch` cases
  ([#1299](https://github.com/melange-re/melange/pull/1299))
- JS generation: don't generate empty `default:` cases in `switch`
  ([#1300](https://github.com/melange-re/melange/pull/1300))
- JS generation: emit `module.exports` in CommonJS instead of `exports.x`
  ([#1314](https://github.com/melange-re/melange/pull/1314))
- JS generation: remove trailing newline after `switch`
  ([#1313](https://github.com/melange-re/melange/pull/1313))
- ffi: allow annotating `@mel.send` FFI with `@mel.this` to specify which
  parameter should represent the "self" argument.
  ([#1303](https://github.com/melange-re/melange/pull/1285),
  [#1310](https://github.com/melange-re/melange/pull/1310))
  - This improvement to the FFI allows expressing more FFI constructs via
    labeled and optionally labeled arguments, e.g. `external foo: value:string
    -> (t [@mel.this]) -> unit = "foo" [@@mel.send]` will now produce
    `t.foo(value)` instead of `value.foo(t)`.
  - It also allows removing usages of `[@mel.send.pipe: t]` in favor of
    `[@mel.send]` with `[@mel.this]`, including when used with `@mel.variadic`.
- ppx: deprecate `[@mel.send.pipe]`
  ([#1321](https://github.com/melange-re/melange/pull/1321))
- core: fix missed optimization on OCaml versions 5.2 and above, caused by
  [ocaml/ocaml#12236](https://github.com/ocaml/ocaml/pull/12236) generating
  multiple function nodes for `fun a -> fun b -> ...` in the Lambda IR
  ([#1253](https://github.com/melange-re/melange/issues/1253),
   [#1323](https://github.com/melange-re/melange/issues/1323)).

4.0.1 2024-06-07
---------------

- Support `-bin-annot-occurrences` on OCaml 5.2
  ([#1132](https://github.com/melange-re/melange/pull/1132))

4.0.0 2024-05-15
---------------

- CLI: passing `--eval` to `melc` now works as expected
  ([#1040](https://github.com/melange-re/melange/pull/1040))
- runtime: add some bindings to `Js.Bigint`
  ([#1044](https://github.com/melange-re/melange/pull/1044))
- core: emit `throw new Error(..)` rather than throwing a JS object with the
  Melange exception payload
  ([#1036](https://github.com/melange-re/melange/pull/1036))
- stdlib: fix runtime primitive for `Float.{min,max}` and related functions
  ([#1050](https://github.com/melange-re/melange/pull/1050))
- core: emit `let` instead of `var` in compiled JS
  ([#1019](https://github.com/melange-re/melange/pull/1019))
- core: in compiled JS, stop generating closures in loops that capture mutable
  variables ([#1020](https://github.com/melange-re/melange/pull/1020))
- runtime: add bindings to `Js.Set`
  ([#1047](https://github.com/melange-re/melange/pull/1047))
- runtime: add minimal bindings for JS iterators ([#1060](https://github.com/melange-re/melange/pull/1060))
- core: in compiled JS, emit `const` for variables that Melange knows aren't
  going to be reassigned
  ([#1019](https://github.com/melange-re/melange/pull/1019),
  [#1059](https://github.com/melange-re/melange/pull/1059)).
- runtime: add minimal bindings for JS iterators
  ([#1060](https://github.com/melange-re/melange/pull/1060))
- core: handle missing `.cmj` when compiling dune virtual libraries
  ([#1067](https://github.com/melange-re/melange/pull/1067), fixes
  [#658](https://github.com/melange-re/melange/issues/658))
- core: print lambda IR after TRMC pass when `--drawlambda` is passed
  ([#1072](https://github.com/melange-re/melange/pull/1072))
- core: remove unnecessary internal code from melange-compiler-libs, slimming
  down the melange executable and speeding up the build
  ([#1075](https://github.com/melange-re/melange/pull/1075))
- core: implement warning 51 in Melange (`wrong-tailcall-expectation`)
    - This warning had previously been disabled entirely in the typechecker
      version that Melange uses. It becomes more important with TRMC support
      added in Melange 2.1.0.
- core: accept `esm{,-global}` in addition to `es6{,-global}` for
  `--mel-module-type`; accept `--mel-module-system` in addition to
  `--mel-module-type` too
  ([#1086](https://github.com/melange-re/melange/pull/1086)).
- core: upgrade the OCaml type checker version to OCaml 5.2
  ([#1074](https://github.com/melange-re/melange/pull/1074))
- core: upgrade the Stdlib to match OCaml 5.2's
  ([#1078](https://github.com/melange-re/melange/pull/1078))
- runtime: add bindings for functions in `WeakMap` and `WeakSet`
  ([#1058](https://github.com/melange-re/melange/pull/1058))
- runtime: add bindings to `Js.Map`
  ([#1101](https://github.com/melange-re/melange/pull/1101))
- core: fix a recursive module code generation bug when submodule names inside
  recursive modules are mangled
  ([#1111](https://github.com/melange-re/melange/pull/1111))

3.0.0 2024-01-28
---------------

- BREAKING: remove `Belt` as a dependency of `Stdlib`
  ([#796](https://github.com/melange-re/melange/pull/796),
  [#797](https://github.com/melange-re/melange/pull/797))
  - Melange no longer includes the `melange.belt` library by default; after
    this release, you need to add `(libraries melange.belt)` to your melange
    stanzas.
- Melange Runtime / Stdlib: remove deprecated modules and functions
  ([#817](https://github.com/melange-re/melange/pull/817)):
    - `Js.List`: use `Stdlib.List` or `Belt.List` instead;
    - `Js.Null_undefined`: use `Js.Nullable` instead;
    - `Js.Option`: use `Stdlib.Option` or `Belt.Option` instead;
    - `Js.Result`: use `Stdlib.Result` or `Belt.Result` instead;
    - `Js.Cast`.
- BREAKING:
    - remove support for `@bs` / `@bs.*` attributes; Melange users should now
      use `[@u]` for uncurried application and `[@mel.*]` as the prefix for the
      FFI attributes ([#818](https://github.com/melange-re/melange/pull/818))
    - remove `[@@mel.val]`, which was redundant in the Melange FFI
      ([#818](https://github.com/melange-re/melange/pull/818))
- BREAKING(runtime): rename a few keys with legacy names
  ([#819](https://github.com/melange-re/melange/pull/819)):
    1. Exception ID `RE_EXN_ID` to `MEL_EXN_ID`
    2. `BS_PRIVATE_NESTED_SOME_NONE` option marker to
       `MEL_PRIVATE_NESTED_SOME_NONE`
- BREAKING(runtime): unify pipe-first / pipe-last libraries in `Js` modules
  ([#731](https://github.com/melange-re/melange/issues/731),
  [#893](https://github.com/melange-re/melange/pull/893),
  [#895](https://github.com/melange-re/melange/pull/895),
  [#899](https://github.com/melange-re/melange/pull/899),
  [#963](https://github.com/melange-re/melange/pull/963),
  [#964](https://github.com/melange-re/melange/pull/964),
  [#965](https://github.com/melange-re/melange/pull/965))
    - Modules ending with `2` (e.g. `Js.String2`, `Js.Array2`,
      `Js.TypedArray2`) are no longer available in Melange
    - The functions in their corresponding modules now take labeled arguments
      and one positional argument, prioritizing the usage of `|>` but still
      allowing `|.` (`->` in Reason) when optionally labeled arguments aren't
      omitted.
- BREAKING(runtime): remove deprecated functions from `Js.*` modules
  ([#897](https://github.com/melange-re/melange/pull/897))
- Consistently handle empty payloads in externals:
  ([#852](https://github.com/melange-re/melange/pull/852))
- Fix crash when pattern matching in the presence of complex constant inlining
  ([#871](https://github.com/melange-re/melange/pull/871))
- Support renaming modules in the output JS with `@mel.as`
  ([#879](https://github.com/melange-re/melange/pull/879))
- Support `@mel.as` in `@mel.obj` labelled arguments
  ([#834](https://github.com/melange-re/melange/pull/834))
- Fix error location for empty string interpolation in `{j| .. |j}`
  ([#888](https://github.com/melange-re/melange/pull/888),
  [#890](https://github.com/melange-re/melange/pull/890))
- Add `Js.Obj.assign` to merge 2 JS objects immutably
  ([#900](https://github.com/melange-re/melange/pull/900),
  [#795](https://github.com/melange-re/melange/pull/795))
- Turn off warning 20 (`ignored-extra-argument`) for `%mel.raw` application
  ([#915](https://github.com/melange-re/melange/pull/915))
- Deprecate non-namespaced FFI attributes such as `@string` or `@obj` in favor
  of e.g. `@mel.string` and `@mel.obj`
  ([#923](https://github.com/melange-re/melange/pull/923))
- Improve error messages returned by `melange.ppx`
  ([#924](https://github.com/melange-re/melange/pull/924),
  [#928](https://github.com/melange-re/melange/pull/928),
  [#931](https://github.com/melange-re/melange/pull/931),
  [#936](https://github.com/melange-re/melange/pull/936))
- Improve error messages in the Melange compiler core
  ([#941](https://github.com/melange-re/melange/pull/941))
- Fix a typo in `Node.node_module` (pa{r,}rent)
  [#929](https://github.com/melange-re/melange/pull/929)
- BREAKING(runtime): Remove `Js.null_undefined` in favor of `Js.nullable`
  ([#930](https://github.com/melange-re/melange/pull/930))
- BREAKING(ppx): disallow attribute payload in `[@mel.new]` in favor of the
  external primitive string
  ([#938](https://github.com/melange-re/melange/pull/938))
- FFI: support `@mel.new` alongisde `@mel.send` / `@mel.send.pipe`
  ([#906](https://github.com/melange-re/melange/pull/906))
- Don't process `[@mel.config]` twice
  ([#940](https://github.com/melange-re/melange/pull/940/))
- BREAKING(ppx): remove `@mel.splice` in favor of `@mel.variadic`
  ([#943](https://github.com/melange-re/melange/pull/943))
- Introduce an `unprocessed` alert to detect unprocessed Melange code, hinting
  users to preprocess with `melange.ppx`
  ([#911](https://github.com/melange-re/melange/pull/911),
  [#945](https://github.com/melange-re/melange/pull/945),
  [#947](https://github.com/melange-re/melange/pull/947))
- Implement more Stdlib functions in modules String, Bytes, Buffer, BytesLabels
  and StringLabels ([#711](https://github.com/melange-re/melange/pull/711),
  [#956](https://github.com/melange-re/melange/pull/956),
  [#958](https://github.com/melange-re/melange/pull/958),
  [#961](https://github.com/melange-re/melange/pull/961))
- BREAKING(runtime): Improve `Js.Int` and change some of its functions to
  pipe-last ([#966](https://github.com/melange-re/melange/pull/966))
- BREAKING(runtime): Improve `Js.Date` and change some of its functions to
  pipe-last ([#967](https://github.com/melange-re/melange/pull/967))
- BREAKING(runtime): Improve `Js.Re` and change some of its functions to
  pipe-last ([#969](https://github.com/melange-re/melange/pull/969),
  [#989](https://github.com/melange-re/melange/pull/989))
- BREAKING(runtime): Improve docstrings in the `Node` library and change some
  of its functions to pipe-last
  ([#970](https://github.com/melange-re/melange/pull/970))
- BREAKING(runtime): Improve `Js.Float` and change some of its functions to
  pipe-last ([#968](https://github.com/melange-re/melange/pull/968))
- BREAKING(runtime): Remove unnecessary `unit` argument from `Js.Math.atan2`
  ([#972](https://github.com/melange-re/melange/pull/972))
- BREAKING(runtime): Add labeled arguments to the callbacks in `Js.Global`
  ([#973](https://github.com/melange-re/melange/pull/973))
- BREAKING(runtime): Add a label to `Js.Dict.map`'s function argument pipe-last
  ([#974](https://github.com/melange-re/melange/pull/974))
- runtime(`Js.String`): deprecate `anchor`, `link` and `substr` functions to
  match the JS standard deprecations
  [#982](https://github.com/melange-re/melange/pull/982)
- Fix error messages related to `[@mel.meth]` arity mismatches
  ([PR](https://github.com/melange-re/melange/pull/986))
- ppx: split `[@@deriving abstract]` into two
  ([#987](https://github.com/melange-re/melange/pull/987)):
    - `[@@deriving jsProperties]` derives a JS object creation function that
      can generate a JS object with optional keys (when using `[@mel.optiona]`)
    - `[@@deriving getSet]` derives getter / setter functions for the JS object
       derived by the underlying record.
- ppx: Deprecate `[@@deriving abstract]`
  ([#979](https://github.com/melange-re/melange/pull/979))
- BREAKING(dom): remove `Dom.Storage2` in favor of `Dom.Storage`
  ([988](https://github.com/melange-re/melange/pull/988))
- playground: fix reporting of PPX alerts
  ([#991](https://github.com/melange-re/melange/pull/991))
- Move the unicode string transformation to the compiler core so that it runs
  after PPX preprocessing
  ([#995](https://github.com/melange-re/melange/pull/995),
  [#1037](https://github.com/melange-re/melange/pull/1037))
    - PPXes will no longer see the internal `*j` delimiter in unicode strings
      and can hook on either `j` or `js`
- Preserve unicode in format strings
  ([#1001](https://github.com/melange-re/melange/pull/1001))
- Support `@mel.as` in `%mel.obj`
  ([#1004](https://github.com/melange-re/melange/pull/1004))
- Upgrade the Melange JS parser to [Flow
  v0.225.1](https://github.com/facebook/flow/releases/tag/v0.225.1)
  ([#1012](https://github.com/melange-re/melange/pull/1012))
- fix: add a newline after `%mel.raw` expressions to avoid breaking JS output
  when they contain single line comments
  ([#1017](https://github.com/melange-re/melange/pull/1017))
- BREAKING(core): only allow strings in `{j| ... |j}` interpolation
  ([#1024](https://github.com/melange-re/melange/pull/1024))

2.2.0 2023-12-05
---------------

- BREAKING(core): require OCaml 5.1.1
  ([#926](https://github.com/melange-re/melange/pull/926))

2.1.0 2023-10-22
---------------

- Add TRMC (Tail Recursion Modulo Cons) support
  ([#743](https://github.com/melange-re/melange/pull/743))
- [playground]: Add `melange.dom` to bundle
  ([#779](https://github.com/melange-re/melange/pull/779))
- Fix `Sys.argv` runtime to match declared type
  ([#791](https://github.com/melange-re/melange/pull/791))
- Make `'a Js.t` abstract (again), fixing a regression when bringing back
  OCaml-style objects BuckleScript
  ([#786](https://github.com/melange-re/melange/pull/786))
- Don't issue "unused attribute" warning for well-formed `@@@mel.config` in
  interface files ([#800](https://github.com/melange-re/melange/pull/800))
- Stop showing `Js__.Js_internal` in types and error messages
  ([#798](https://github.com/melange-re/melange/pull/798))
- Fix printing of OCaml-style objects and uncurried application
  ([#807](https://github.com/melange-re/melange/pull/807))

2.0.0 2023-09-13
---------------

- Build executables for bytecode-only platforms too
  ([#596](https://github.com/melange-re/melange/pull/596))
- Move the entire builtin PPX to `melange.ppx`. Preprocessing with
  `melange.ppx` will needed in most cases going forward, as it's responsible
  for processing `external` declarations, `@deriving` attributes and more,
  compared to the previous release where `melange.ppx` just processed AST
  extension nodes ([#583](https://github.com/melange-re/melange/pull/583))
- Remove old BuckleScript-style conditional compilation
  ([#605](https://github.com/melange-re/melange/pull/605))
- Don't emit JS import / require paths with `foo/./bar.js`
  ([#598](https://github.com/melange-re/melange/issues/598),
  [#612](https://github.com/melange-re/melange/pull/612))
- Wrap the melange runtime
  ([#624](https://github.com/melange-re/melange/pull/624),
  [#637](https://github.com/melange-re/melange/pull/637)). After this change,
  Melange exposes fewer toplevel modules. Melange runtime / stdlib modules are
  now wrapped under:
    - `Caml*` / `Curry` modules are part of the runtime and keep being exposed
      as before
    - `Js.*` contains all the modules previously accessible via `Js_*`, e.g.
      `Js_int` -> `Js.Int`
    - `Belt.*` wraps all the `Belt` modules; `Belt_List` etc. are not exposed
      anymore, but rather nested under `Belt`, e.g. `Belt.List`
    - `Node.*`: we now ship a `melange.node` library that includes the modules
      containing Node.js bindings. After this change, users will have to depend
      on `melange.node` explicitly in order to use the `Node.*` modules
    - `Dom.*`: we now ship a `melange.dom` library that includes the modules
      containing Node.js bindings. This library is included by default so the
      `Dom` module will always be available in Melange projects.
- Disable warning 61 (`unboxable-type-in-prim-decl`) for externals generated by
  Melange ([#641](https://github.com/melange-re/melange/pull/641),
  [#643](https://github.com/melange-re/melange/pull/643))
- Add `--rectypes` ([#644](https://github.com/melange-re/melange/pull/644)) to
  enable [recursive
  types](https://v2.ocaml.org/releases/5.0/htmlman/types.html#sss:typexpr-aliased-recursive)
- [melange.ppx]: Deprecate `bs.*` attributes in favor of `mel.*`
  ([#566](https://github.com/melange-re/melange/issues/566),
  [#662](https://github.com/melange-re/melange/pull/662),
  [#663](https://github.com/melange-re/melange/pull/663))
- [melange]: Fix field access code generation when `open`in inline functor
  applications ([#661](https://github.com/melange-re/melange/pull/661),
  [#664](https://github.com/melange-re/melange/pull/664))
- [melange]: Upgrade the OCaml typechecker version to 5.1
  ([#668](https://github.com/melange-re/melange/pull/668))
- [melange.ppx]: Deprecate `[@@mel.val]` and suggest its removal. This
  attribute is redundant and unnecessary
  ([#675](https://github.com/melange-re/melange/issues/675),
  [#678](https://github.com/melange-re/melange/pull/678))
- [melange]: remove old, unused CLI flags: `-bs-ns`, `-bs-cmi`, `-bs-cmj`,
  `-bs-no-builtin-ppx`, `-bs-super-errors`
  ([#686](https://github.com/melange-re/melange/pull/686)).
- [melange]: generate correct code for types with the `option` shape
  ([#700](https://github.com/melange-re/melange/pull/700)).
- [melange]: stop exporting `$$default` in the generated JavaScript when using
  ES6 default exports `let default = ..`
  ([#708](https://github.com/melange-re/melange/pull/708)).
- [melange]: allow exporting invalid OCaml identifiers in the resulting
  JavaScript with `@mel.as`
  ([#714](https://github.com/melange-re/melange/pull/714), fixes
  [#713](https://github.com/melange-re/melange/pull/713)).
- [melange]: Allow using `@mel.as` in external declarations without explicitly
  annotating `@mel.{string,int}`
  ([#722](https://github.com/melange-re/melange/pull/722), fixes
  [#578](https://github.com/melange-re/melange/issues/578)).
- [melange]: Allow using `@mel.unwrap` in external declarations with `@mel.obj`
  ([#724](https://github.com/melange-re/melange/pull/724), fixes
  [#679](https://github.com/melange-re/melange/issues/679)).
- [melange]: Support renaming fields in inline records / record extensions with
  `@mel.as` ([#732](https://github.com/melange-re/melange/pull/732), fixes
  [#730](https://github.com/melange-re/melange/issues/730)).

1.0.0 2023-05-31
---------------

- melange: print an error message if `$MELANGELIB` is set to a directory that
  doesn't exist ([#449](https://github.com/melange-re/melange/pull/449))
- melange: fix bug where `--bs-module-name` didn't always affect generated JS
  file casing ([#446](https://github.com/melange-re/melange/pull/446))
- melange: fix bug where `-o output.js` didn't always write a JavaScript file
  ([#454](https://github.com/melange-re/melange/pull/454))
- melange: remove the `-bs-read-cmi` flag in favor of the builtin
  `-intf-suffix` flag, standard in OCaml
  ([#458](https://github.com/melange-re/melange/pull/458),
  [#460](https://github.com/melange-re/melange/pull/460))
- melange: return an actionable error message when no output is specified
  with `-impl` / `-intf`
  ([#465](https://github.com/melange-re/melange/pull/465),
  [#466](https://github.com/melange-re/melange/pull/466))
- melange: use `Object.prototype.hasOwnProperty` in the `Caml_obj` runtime
  ([#469](https://github.com/melange-re/melange/pull/469))
- melange: transform
  [`NonEscapeCharacter`](https://tc39.es/ecma262/#prod-NonEscapeCharacter)
  correctly in JS strings (those written using `{js|string here|js}`)
  ([#469](https://github.com/melange-re/melange/pull/469))
- melange: define `MELANGE` conditional compilation variable
  ([#472](https://github.com/melange-re/melange/pull/472))
- melange: Make `Pervasives` exactly match the `Stdlib` behavior
  ([#476](https://github.com/melange-re/melange/pull/476))
- melange: fix unbound error when trying to use `Printexc.exn_slot_id`
  ([#482](https://github.com/melange-re/melange/pull/482))
- melange: fix codegen issue accessing a nested module path that is also
  `include`d ([#487](https://github.com/melange-re/melange/pull/487))
- melange: preserve the correct command-line order for load path directories
  ([#492](https://github.com/melange-re/melange/pull/492))
- melange: respect the `-nostdlib` option; don't add stdlib / runtime to the
  load path in that case
  ([#496](https://github.com/melange-re/melange/pull/496))
- melange: build the Melange runtime / stdlib / runtime tests with the dune
  integration ([#493](https://github.com/melange-re/melange/pull/493)). Thus
  melange now requires Dune 3.8.
- melange: allow shadowing sub-modules of Stdlib in user projects
  ([#512](https://github.com/melange-re/melange/pull/512))
- melange, reactjs-jsx-ppx: introduce a `reactjs-jsx-ppx` package, remove its
  dependency from melange
  ([#517](https://github.com/melange-re/melange/pull/517))
- melange: remove the `--bs-jsx <version>` flag from `melc` now that
  `reactjs-jsx-ppx` is a separate package
  ([#525](https://github.com/melange-re/melange/pull/525))
- melange: add `melpp` executable to preprocess `#if` conditionals with the
  melange parser ([#539](https://github.com/melange-re/melange/pull/539))
- mel: delete the `mel` package. The dune integration is now the only
  officially supported workflow for orchestrating melange builds
  ([#546](https://github.com/melange-re/melange/pull/546))
- melange: Extract `melange.ppx` from the melange package. This preprocessing
  step interprets extensions such as `%bs.obj`, `%bs.raw` and `%bs.re`,
  `[@@deriving {abstract,accessors,jsConverters}]` and `external` declarations.
  ([#534](https://github.com/melange-re/melange/pull/534))
- melange: allow installing melange in more OCaml versions and compiler
  switches. Melange now migrates binary AST to the version it understands
  ([#548](https://github.com/melange-re/melange/pull/548))
- melange: don't run anonymous args function from
  `[@@@bs.config {flags = [| ... |]}]` attributes
  ([#554](https://github.com/melange-re/melange/pull/554))
- melange: add `--preamble` flag to add a preamble to emitted JS. An example is
  `"use client";` in React Server Components, which needs to appear before
  imports ([#545](https://github.com/melange-re/melange/pull/545),
  [#574](https://github.com/melange-re/melange/pull/574))
- melange: turn off warning 20 (`ignore-extra-argument`) by default. This
  warning is rarely useful in Melange due to false positives when invoking
  functions defined with `%bs.raw`
  ([#488](https://github.com/melange-re/melange/pull/488),
  [#576](https://github.com/melange-re/melange/pull/576))

0.3.2 2022-11-19
---------------

- `ppx_rescript_compat` (ReScript compatibility layer): fix conversion for
  cases such as `foo["bar"] = assignment`
  ([#441](https://github.com/melange-re/melange/pull/441)):
  - These are now correctly converted to the OCaml equivalent:
    `foo##bar #= assignment`
- mel: fix merlin generation, broken since `mel` was moved to its own package
  ([#442](https://github.com/melange-re/melange/pull/442))

0.3.1 2022-11-16
---------------

- Disable warning 69 (`unused-field` in record) for the private record
  generated by the `bs.deriving` attribute
  ([#414](https://github.com/melange-re/melange/pull/414))
- Disable warning 20 (`ignored-extra-argument`) when applying
  `foo##fn arg1 arg2`
  ([#416](https://github.com/melange-re/melange/pull/416)):
  - in cases such as `external x : < .. > Js.t = ""`, the typechecker doesn't
    know the arity of the function, even though Melange will emit an uncurried
    function call.
- Disable warning 61 (`unboxable-type-in-prim-decl`) in `external` declarations
  ([#415](https://github.com/melange-re/melange/pull/415)):
  - Melange externals are substantially different from OCaml externals. This
    warning doesn't make sense in a JS runtime.
- melc: introduce `--bs-module-name` flag to specify the original file name for
  the current compilation unit
  ([#413](https://github.com/melange-re/melange/pull/413))
  - Dune's namespacing implementation generates modules such as
    `lib__Original_name`. Passing `--bs-module-name original_name` allows
    melange to issue correct `import` / `require` statements to the unmangled
    JS file names.

0.3.0 2022-11-06
---------------

- melange Introduce 2 explicit modes of JavaScript compilation:
  - "Batch compilation": produces `.cmj` and `.js` files at the same time (this
    is the previous behavior -- using `--bs-package-output
    MODULE_SYSTEM:REL_PATH:JS_EXTENSION`)
  - "Separate emission": produces _only_ `.cmj` files with `--bs-stop-after-cmj
    --bs-package-output REL_PATH_ONLY`, and allows emitting JavaScript files
    separately, with `--bs-module-type MODULE_SYSTEM -o
    TARGET_FILE.JS_EXTENSION`
  ([#384](https://github.com/melange-re/melange/pull/384))
- mel: Fix `mel build --watch` exiting after the first change
  ([#401](https://github.com/melange-re/melange/pull/401))
- melange: Remove dependency on `reason`. Reason syntax users should install`
  reason` from their preferred package manager instead, and Melange / Dune will
  find it in `$PATH` ([#409](https://github.com/melange-re/melange/pull/409))
- melange: Remove dependency on `napkin` (the ReScript syntax parser). Users
  that depend on libraries written in ReScript syntax should install the `mel`
  package and Melange / Dune will find the `rescript_syntax` binary in `$PATH`
  ([#411](https://github.com/melange-re/melange/pull/411))

0.2.0 2022-10-24
--------------

- Initial release supporting OCaml 4.14.

0.1.0 2022-03-08
--------------

- Initial public release

This is the only release of Melange that supports OCaml 4.12.
