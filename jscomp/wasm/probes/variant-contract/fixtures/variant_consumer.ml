let count (value : int Variant_provider.common) =
  match value with
  | Variant_provider.Empty -> 0
  | Variant_provider.One payload -> payload
  | Variant_provider.Two (payload, other) -> payload + other

let result = count (Variant_provider.One 42)
