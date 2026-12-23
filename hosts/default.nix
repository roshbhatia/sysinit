{ personal, nixosFeatures }:

{
  arrakis = import ./arrakis { inherit personal nixosFeatures; };
  lv426 = import ./lv426 { inherit personal; };
  urth = import ./urth { inherit personal nixosFeatures; };
  vorgossos = import ./vorgossos { inherit personal nixosFeatures; };
}
