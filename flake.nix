{
  description = "bidama-shinchoku, a blue distribution";

  inputs.blue.url = "github:pleme-io/blue";

  outputs = { blue, ... }: blue.lib.project {
    src = ./.;
    shards.heni-mutations = { env = "HENI_SPEC"; dir = "heni/mutations"; suffix = ".json"; };
  };
}
