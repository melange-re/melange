type wide17 = {
  a0:int; a1:int; a2:int; a3:int; a4:int; a5:int; a6:int; a7:int; a8:int;
  a9:int; a10:int; a11:int; a12:int; a13:int; a14:int; a15:int; a16:int;
}

let make i = {
  a0=i; a1=i+1; a2=i+2; a3=i+3; a4=i+4; a5=i+5; a6=i+6; a7=i+7; a8=i+8;
  a9=i+9; a10=i+10; a11=i+11; a12=i+12; a13=i+13; a14=i+14; a15=i+15; a16=i+16;
}
let sum x = x.a0+x.a1+x.a2+x.a3+x.a4+x.a5+x.a6+x.a7+x.a8+x.a9+x.a10+x.a11+x.a12+x.a13+x.a14+x.a15+x.a16
let trace = [| sum (make 1) |]
