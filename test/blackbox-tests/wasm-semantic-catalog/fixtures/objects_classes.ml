class counter initial = object(self)
  val mutable value = initial
  method value = value
  method add n = value <- value + n; self#value
  method alias = self
end

class offset_counter initial offset = object
  inherit counter initial as super
  method! add n = super#add (n + offset)
end

let immediate = object method value = 7 method twice = 14 end
let base = new counter 10
let derived = new offset_counter 20 3
let trace = [| immediate#value; immediate#twice; base#add 2; derived#add 4; if base#alias == base then 1 else 0 |]
