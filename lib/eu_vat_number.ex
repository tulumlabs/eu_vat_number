defmodule EuVatNumber do
  @moduledoc """
  Structural validation of EU VAT identification numbers and of Spain's NIF
  in all its forms (no network), and generation of valid numbers for the
  countries in `generatable_codes/0` (see `generate/2`).

  The first argument is a VIES VAT prefix code, not an ISO 3166 country code.
  They coincide for 26 of 27 EU member states; Greece uses `:EL` in the VIES
  system but `:GR` in ISO 3166.

  Numbers are bare: no country prefix, no spaces or separators, capital letters.

  Reference implementations consulted during porting:
    * valvat (Ruby): https://github.com/yolk/valvat
  """

  @vies_codes ~w(AT BE BG CY CZ DE DK EE EL ES FI FR HR HU IE IT
                 LT LU LV MT NL PL PT RO SE SI SK)a

  @es_dni_regex ~r/^\d{8}[A-Z]$/
  # NIE (X, Y, Z) and the NIFs AEAT assigns to natural persons (K, L, M).
  @es_lettered_person_regex ~r/^[KLMXYZ]\d{7}[A-Z]$/
  @es_cif_regex ~r/^[A-HJNP-SUVW]\d{7}[0-9A-J]$/

  @generatable_codes [:ES]

  @type vies_code ::
          :AT
          | :BE
          | :BG
          | :CY
          | :CZ
          | :DE
          | :DK
          | :EE
          | :EL
          | :ES
          | :FI
          | :FR
          | :HR
          | :HU
          | :IE
          | :IT
          | :LT
          | :LU
          | :LV
          | :MT
          | :NL
          | :PL
          | :PT
          | :RO
          | :SE
          | :SI
          | :SK

  @doc """
  Whether `number` is well formed and its check digits hold for the VIES code
  `code`. An unsupported code returns false.

  For `:ES`, every form of NIF counts: DNI, NIE, K, L, M and entities.

      iex> EuVatNumber.valid?(:ES, "K1234567L")
      true
      iex> EuVatNumber.valid?(:DE, "280857971")
      true
      iex> EuVatNumber.valid?(:GR, "094429812")
      false
  """
  @spec valid?(vies_code, String.t()) :: boolean
  def valid?(code, number) when code in @vies_codes and is_binary(number),
    do: do_valid?(code, number)

  def valid?(code, number) when is_atom(code) and is_binary(number), do: false

  @doc """
  Whether `number` is the NIF of a natural person: a DNI, a NIE, or a NIF that
  starts with K, L or M. Never an entity's NIF (CIF).
  """
  @spec es_natural_person?(String.t()) :: boolean
  def es_natural_person?(number) when is_binary(number) do
    cond do
      Regex.match?(@es_dni_regex, number) -> es_dni_checksum?(number)
      Regex.match?(@es_lettered_person_regex, number) -> es_lettered_person_checksum?(number)
      true -> false
    end
  end

  @doc "The 27 VIES codes `valid?/2` supports."
  @spec supported_codes() :: [vies_code]
  def supported_codes, do: @vies_codes

  @doc """
  The VIES codes `generate/2` and `space_size/2` support.

      iex> EuVatNumber.generatable_codes()
      [:ES]
  """
  @spec generatable_codes() :: [vies_code]
  def generatable_codes, do: @generatable_codes

  @doc """
  A valid number for the VIES code `code`, bare like the numbers `valid?/2`
  takes.

  ## Index contract

  For a given code and options, `:index` maps each integer in
  `0..space_size(code, options) - 1` to exactly one valid number:

    * every index in the space gives a number that `valid?/2` accepts;
    * different indexes always give different numbers, so disjoint index
      ranges give disjoint sets of numbers;
    * the same index always gives the same number;
    * an index outside the space, or one that is not an integer, raises
      `ArgumentError`.

  Indexes follow each country's documented order, not a shuffle. Without
  `:index`, `generate/2` draws an index uniformly with `:rand` and maps it,
  so seeding `:rand` repeats a run.

  ## Options

    * `:index` - the index to map, as above.
    * `:type` - narrows the space for countries with several kinds of number.
    * `:letter` - fixes the initial letter, for the types that allow it.

  An unknown option, an option the code does not allow, or a code without a
  generator (see `generatable_codes/0`) raises `ArgumentError`.

  ## Spain (`:ES`)

  `:type` is one of:

    * `:dni` - index n is the DNI whose 8 digits are n, zero-padded, plus its
      letter.
    * `:nie` - X, then Y, then Z, each followed by 7 digits. `:letter` picks
      one of `"X"`, `"Y"` or `"Z"`.
    * `:natural` - the `:dni` space, then X, Y and Z, then K, L and M, each
      followed by 7 digits. These numbers pass `es_natural_person?/1`.
    * `:entity` - the 17 CIF letters in the order A to H, J, N, P to S, U, V
      and W, each followed by 7 digits. `:letter` picks one. A letter whose
      control may be a digit or a letter gets the digit.

  Without `:type`, the `:natural` space comes first, then the `:entity` space.

      iex> EuVatNumber.generate(:ES, type: :dni, index: 12_345_678)
      "12345678Z"
      iex> EuVatNumber.generate(:ES, type: :nie, letter: "X", index: 1_234_567)
      "X1234567L"
      iex> EuVatNumber.generate(:ES, type: :entity, letter: "B", index: 1_234_567)
      "B12345674"
      iex> EuVatNumber.generate(:ES, type: :natural, index: 100_000_000)
      "X0000000T"
      iex> EuVatNumber.valid?(:ES, EuVatNumber.generate(:ES))
      true
  """
  @spec generate(vies_code, keyword) :: String.t()
  def generate(code, options \\ []) when is_atom(code) and is_list(options) do
    generator!(code)
    options = Keyword.validate!(options, [:type, :letter, :index])
    {index, options} = {Keyword.fetch(options, :index), Keyword.delete(options, :index)}
    size = space_size(code, options)

    index =
      case index do
        :error ->
          :rand.uniform(size) - 1

        {:ok, n} when is_integer(n) and n >= 0 and n < size ->
          n

        {:ok, other} ->
          raise ArgumentError,
                "index must be an integer in 0..#{size - 1}, got: #{inspect(other)}"
      end

    do_generate(code, options, index)
  end

  @doc """
  How many numbers `generate/2` can give for `code` and `options`: its
  indexes run from 0 to `space_size(code, options) - 1`. Takes the options
  of `generate/2` except `:index`.

      iex> EuVatNumber.space_size(:ES, type: :dni)
      100_000_000
      iex> EuVatNumber.space_size(:ES, type: :entity, letter: "B")
      10_000_000
      iex> EuVatNumber.space_size(:ES)
      330_000_000
  """
  @spec space_size(vies_code, keyword) :: pos_integer
  def space_size(code, options \\ []) when is_atom(code) and is_list(options) do
    generator!(code)
    do_space_size(code, Keyword.validate!(options, [:type, :letter]))
  end

  defp generator!(code) when code in @generatable_codes, do: :ok

  defp generator!(code) do
    raise ArgumentError,
          "no generator for #{inspect(code)}; generatable codes: #{inspect(@generatable_codes)}"
  end

  # ── Per-country dispatch ─────────────────────────────────────────────
  # Each VIES code in @vies_codes has its own do_valid?/2 clause below.

  # ── Spain (NIF umbrella: DNI, NIE, K/L/M, CIF) ───────────────────────
  # https://sede.agenciatributaria.gob.es/Sede/ayuda/manuales-videos-folletos/manuales-practicos/guia-practica-cumplimentacion-modelo-censal-036/anexos/anexo-01-solicitud-nif-documentacion-aportar/informacion-sobre-numero-identificacion-fiscal/composicion-nif/personas-fisicas.html
  defp do_valid?(:ES, number) do
    es_natural_person?(number) or
      (Regex.match?(@es_cif_regex, number) and es_cif_checksum?(number))
  end

  # ── France ───────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/fr.rb
  @fr_regex ~r/^[A-HJ-NP-Z0-9]{2}\d{9}$/
  defp do_valid?(:FR, number) do
    Regex.match?(@fr_regex, number) and fr_checksum?(number)
  end

  # ── Germany ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/de.rb
  @de_regex ~r/^\d{9}$/
  defp do_valid?(:DE, number) do
    Regex.match?(@de_regex, number) and de_checksum?(number)
  end

  # ── Netherlands ──────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/nl.rb
  @nl_regex ~r/^\d{9}B\d{2}$/
  defp do_valid?(:NL, number) do
    Regex.match?(@nl_regex, number) and nl_checksum?(number)
  end

  # ── Austria ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/at.rb
  @at_regex ~r/^U\d{8}$/
  defp do_valid?(:AT, number) do
    Regex.match?(@at_regex, number) and at_checksum?(number)
  end

  # ── Belgium ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/be.rb
  @be_regex ~r/^0\d{9}$/
  defp do_valid?(:BE, number) do
    Regex.match?(@be_regex, number) and be_checksum?(number)
  end

  # ── Ireland ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/ie.rb
  # Two formats accepted: new (\d{7}[A-W][A-W]?) and old (\d[A-Z*+]\d{5}[A-W]),
  # converted to new format before checksum.
  @ie_new_regex ~r/^\d{7}[A-W][A-W]?$/
  @ie_old_regex ~r/^\d[A-Z*+]\d{5}[A-W]$/
  defp do_valid?(:IE, number) do
    cond do
      Regex.match?(@ie_new_regex, number) -> ie_checksum?(number)
      Regex.match?(@ie_old_regex, number) -> ie_checksum?(ie_old_to_new(number))
      true -> false
    end
  end

  # ── Luxembourg ───────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/lu.rb
  @lu_regex ~r/^\d{8}$/
  defp do_valid?(:LU, number) do
    Regex.match?(@lu_regex, number) and lu_checksum?(number)
  end

  # ── Italy ────────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/it.rb
  @it_regex ~r/^\d{11}$/
  defp do_valid?(:IT, number) do
    Regex.match?(@it_regex, number) and it_checksum?(number)
  end

  # ── Portugal ─────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/pt.rb
  @pt_regex ~r/^\d{9}$/
  defp do_valid?(:PT, number) do
    Regex.match?(@pt_regex, number) and pt_checksum?(number)
  end

  # ── Denmark ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/dk.rb
  @dk_regex ~r/^\d{8}$/
  defp do_valid?(:DK, number) do
    Regex.match?(@dk_regex, number) and dk_checksum?(number)
  end

  # ── Finland ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/fi.rb
  @fi_regex ~r/^\d{8}$/
  defp do_valid?(:FI, number) do
    Regex.match?(@fi_regex, number) and fi_checksum?(number)
  end

  # ── Sweden ───────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/se.rb
  @se_regex ~r/^\d{10}01$/
  defp do_valid?(:SE, number) do
    Regex.match?(@se_regex, number) and se_checksum?(number)
  end

  # ── Estonia ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/ee.rb
  @ee_regex ~r/^\d{9}$/
  defp do_valid?(:EE, number) do
    Regex.match?(@ee_regex, number) and ee_checksum?(number)
  end

  # ── Poland ───────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/pl.rb
  @pl_regex ~r/^\d{10}$/
  defp do_valid?(:PL, number) do
    Regex.match?(@pl_regex, number) and pl_checksum?(number)
  end

  # ── Croatia ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/hr.rb
  @hr_regex ~r/^\d{11}$/
  defp do_valid?(:HR, number) do
    Regex.match?(@hr_regex, number) and hr_checksum?(number)
  end

  # ── Hungary ──────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/hu.rb
  @hu_regex ~r/^\d{8}$/
  defp do_valid?(:HU, number) do
    Regex.match?(@hu_regex, number) and hu_checksum?(number)
  end

  # ── Slovenia ─────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # Port reference: https://github.com/yolk/valvat/blob/master/lib/valvat/checksum/si.rb
  @si_regex ~r/^\d{8}$/
  defp do_valid?(:SI, number) do
    Regex.match?(@si_regex, number) and si_checksum?(number)
  end

  # ── Slovakia ─────────────────────────────────────────────────────────
  # https://en.wikipedia.org/wiki/VAT_identification_number
  # No valvat port (SK is absent from valvat's checksum directory); the
  # algorithm is the simple "10-digit integer divisible by 11" rule from
  # the Wikipedia reference.
  @sk_regex ~r/^\d{10}$/
  defp do_valid?(:SK, number) do
    Regex.match?(@sk_regex, number) and sk_checksum?(number)
  end

  # ── Bulgaria ─────────────────────────────────────────────────────────
  # https://www.registryagency.bg/bg/registri/registar-bulstat/
  # Algorithm: BULSTAT Law §18 (Bulgarian Registry Agency), cross-validated
  # from open implementations.
  @bg_regex ~r/^\d{9,10}$/
  defp do_valid?(:BG, number) do
    Regex.match?(@bg_regex, number) and bg_checksum?(number)
  end

  # ── Cyprus ───────────────────────────────────────────────────────────
  # https://www.mof.gov.cy/mof/tax/taxdep.nsf/page86_en/page86_en?opendocument=
  # Algorithm: Cyprus Tax Department published rules, sourced from
  # cross-validated open implementations.
  @cy_regex ~r/^\d{8}[A-Z]$/
  defp do_valid?(:CY, number) do
    Regex.match?(@cy_regex, number) and cy_checksum?(number)
  end

  # ── Czech Republic ───────────────────────────────────────────────────
  # https://adisspr.mfcr.cz/dpr/DphReg
  # Algorithm: Czech Financial Administration DPH register (IČO and
  # rodné číslo specifications), cross-validated from open implementations.
  @cz_regex ~r/^\d{8,10}$/
  defp do_valid?(:CZ, number) do
    Regex.match?(@cz_regex, number) and cz_checksum?(number)
  end

  # ── Greece ───────────────────────────────────────────────────────────
  # https://www.aade.gr/en/myaadelive-tax-identification-number-afm-password
  # Algorithm: AADE (Greek tax authority) AFM specification, sourced from
  # cross-validated open implementations.
  @el_regex ~r/^\d{9}$/
  defp do_valid?(:EL, number) do
    Regex.match?(@el_regex, number) and el_checksum?(number)
  end

  # ── Lithuania ────────────────────────────────────────────────────────
  # https://www.vmi.lt
  # Algorithm: Lithuanian State Tax Inspectorate (VMI), cross-validated
  # from open implementations.
  @lt_regex ~r/^(\d{9}|\d{12})$/
  defp do_valid?(:LT, number) do
    Regex.match?(@lt_regex, number) and lt_checksum?(number)
  end

  # ── Latvia ───────────────────────────────────────────────────────────
  # https://www.vid.gov.lv/en/value-added-tax
  # Algorithm: Latvian State Revenue Service (VID), per personas kods and
  # legal-entity specifications, cross-validated from open implementations.
  @lv_regex ~r/^\d{11}$/
  defp do_valid?(:LV, number) do
    Regex.match?(@lv_regex, number) and lv_checksum?(number)
  end

  # ── Malta ────────────────────────────────────────────────────────────
  # https://cfr.gov.mt/en/vat/general_information/Pages/default.aspx
  # Algorithm: Malta CFR VAT registration rules, sourced from
  # cross-validated open implementations.
  @mt_regex ~r/^\d{8}$/
  defp do_valid?(:MT, number) do
    Regex.match?(@mt_regex, number) and mt_checksum?(number)
  end

  # ── Romania ──────────────────────────────────────────────────────────
  # https://ro.wikipedia.org/wiki/Cod_de_identificare_fiscal%C4%83
  # Algorithm: ANAF specification, reproduced on Romanian Wikipedia.
  @ro_regex ~r/^\d{2,10}$/
  defp do_valid?(:RO, number) do
    Regex.match?(@ro_regex, number) and ro_checksum?(number)
  end

  # ── Shared helpers ───────────────────────────────────────────────────

  # Convert a binary of ASCII digits to a list of integers (0-9).
  defp digits(binary), do: for(<<d <- binary>>, do: d - ?0)

  # Sum of decimal digits of an integer (e.g. 14 → 5).
  defp digit_sum(n), do: n |> Integer.digits() |> Enum.sum()

  # Sum of digit-by-weight products. The optional `transform` is applied to
  # each `d * w` before summing — used by Luhn-style variants that take the
  # digit sum of the weighted product (e.g. AT).
  defp weighted_sum(digit_list, weights, transform \\ & &1) do
    digit_list
    |> Enum.zip(weights)
    |> Enum.reduce(0, fn {d, w}, acc -> acc + transform.(d * w) end)
  end

  # Luhn checksum sum: from rightmost, alternate digits are doubled and
  # digit-summed; non-doubled digits contribute as-is. Used both to test
  # Luhn validity (sum mod 10 == 0) and to derive a missing check digit.
  defp luhn_sum(binary) do
    binary
    |> digits()
    |> Enum.reverse()
    |> Enum.with_index()
    |> Enum.reduce(0, fn {d, i}, acc ->
      contribution = if rem(i, 2) == 1, do: digit_sum(d * 2), else: d
      acc + contribution
    end)
  end

  # Standard Luhn validity check.
  defp luhn?(binary), do: rem(luhn_sum(binary), 10) == 0

  # ── Spain checksum helpers ───────────────────────────────────────────
  # Each helper computes the control character, so validation and
  # generation share one algorithm.

  # DNI: mod-23 of the 8-digit body indexes into "TRWAGMYFPDXBNJZSQVHLCKE"
  # https://en.wikipedia.org/wiki/Documento_Nacional_de_Identidad_(Spain)#Number_and_letter
  @dni_letters "TRWAGMYFPDXBNJZSQVHLCKE"
  defp es_dni_checksum?(<<digits::binary-size(8), letter::binary-size(1)>>),
    do: letter == es_dni_letter(digits)

  defp es_dni_letter(digits), do: String.at(@dni_letters, rem(String.to_integer(digits), 23))

  # NIE and K/L/M NIF: the DNI check over the 7 digits, led by the initial
  # letter's weight: 0, 1 or 2 for a NIE's X, Y or Z, and none (0) for K, L
  # or M. AEAT's note "Número de Identificación Fiscal (N.I.F.)" (D.I.T.,
  # 2008): the algorithm "es exactamente el mismo para todas las
  # configuraciones de NIFs de personas físicas" and applies to "los 8
  # dígitos del DNI o los siete dígitos siguientes a la letra inicial en el
  # resto de los casos"; only X, Y and Z add a weight.
  # https://www.caib.es/sites/civitasmanualsisuport/f/41519
  defp es_lettered_person_checksum?(
         <<prefix::binary-size(1), digits::binary-size(7), letter::binary-size(1)>>
       ),
       do: letter == es_lettered_person_letter(prefix, digits)

  defp es_lettered_person_letter(prefix, digits) do
    weight =
      case prefix do
        "Y" -> "1"
        "Z" -> "2"
        _x_k_l_or_m -> "0"
      end

    es_dni_letter(weight <> digits)
  end

  # CIF: Luhn checksum over the 7-digit body; control char is digit or
  # letter depending on the first letter category.
  # https://en.wikipedia.org/wiki/VAT_identification_number
  defp es_cif_checksum?(<<first::binary-size(1), body::binary-size(7), control::binary-size(1)>>),
    do: control in es_cif_controls(first, body)

  # The control characters an entity's NIF accepts, the digit first when
  # both a digit and a letter are allowed.
  defp es_cif_controls(first, body) do
    sum = luhn_sum(body <> "0")
    check = rem(10 - rem(sum, 10), 10)
    check_digit = Integer.to_string(check)
    check_letter = String.at("JABCDEFGHI", check)

    cond do
      first in ~w(A B E H) -> [check_digit]
      first in ~w(P Q R S N W) -> [check_letter]
      true -> [check_digit, check_letter]
    end
  end

  # ── Spain generation ─────────────────────────────────────────────────
  # A space is a list of blocks {prefix, width}, in index order. A block
  # holds the prefix followed by every `width`-digit body in ascending
  # order, each closed by its control character.

  @es_types [:dni, :nie, :natural, :entity]
  @es_nie_letters ~w(X Y Z)
  @es_entity_letters ~w(A B C D E F G H J N P Q R S U V W)

  defp do_space_size(:ES, options) do
    options |> es_blocks() |> Enum.map(fn {_prefix, width} -> 10 ** width end) |> Enum.sum()
  end

  defp do_generate(:ES, options, index), do: es_generate(es_blocks(options), index)

  defp es_generate([{prefix, width} | blocks], index) do
    if index < 10 ** width do
      digits = index |> Integer.to_string() |> String.pad_leading(width, "0")
      prefix <> digits <> es_control(prefix, digits)
    else
      es_generate(blocks, index - 10 ** width)
    end
  end

  defp es_control("", digits), do: es_dni_letter(digits)

  defp es_control(prefix, digits) when prefix in ~w(X Y Z K L M),
    do: es_lettered_person_letter(prefix, digits)

  defp es_control(prefix, digits), do: hd(es_cif_controls(prefix, digits))

  defp es_blocks(options), do: es_blocks(options[:type], Keyword.fetch(options, :letter))

  defp es_blocks(type, _letter) when not is_nil(type) and type not in @es_types do
    raise ArgumentError,
          "unknown :type #{inspect(type)} for :ES; expected one of #{inspect(@es_types)}"
  end

  defp es_blocks(nil, :error), do: es_blocks(:natural, :error) ++ es_blocks(:entity, :error)
  defp es_blocks(:dni, :error), do: [{"", 8}]
  defp es_blocks(:nie, :error), do: for(letter <- @es_nie_letters, do: {letter, 7})
  defp es_blocks(:nie, {:ok, letter}) when letter in @es_nie_letters, do: [{letter, 7}]
  defp es_blocks(:natural, :error), do: [{"", 8} | for(l <- ~w(X Y Z K L M), do: {l, 7})]
  defp es_blocks(:entity, :error), do: for(letter <- @es_entity_letters, do: {letter, 7})
  defp es_blocks(:entity, {:ok, letter}) when letter in @es_entity_letters, do: [{letter, 7}]
  defp es_blocks(type, {:ok, letter}), do: raise(ArgumentError, es_letter_error(type, letter))

  defp es_letter_error(:nie, letter),
    do:
      "letter #{inspect(letter)} is not a NIE letter; expected one of #{inspect(@es_nie_letters)}"

  defp es_letter_error(:entity, letter),
    do:
      "letter #{inspect(letter)} is not an entity letter; expected one of #{inspect(@es_entity_letters)}"

  defp es_letter_error(type, _letter),
    do: ":letter is allowed only with type: :nie or type: :entity, got type: #{inspect(type)}"

  # ── France checksum helpers ──────────────────────────────────────────
  # FR: old format (numeric 2-char key) has a published checksum;
  # new format (alphabetic key) has none — regex match is sufficient.
  # https://en.wikipedia.org/wiki/VAT_identification_number
  defp fr_checksum?(<<key::binary-size(2), siren::binary-size(9)>>) do
    if Regex.match?(~r/^\d{2}$/, key) do
      siren_int = String.to_integer(siren)
      expected = rem(12 + 3 * rem(siren_int, 97), 97)
      String.to_integer(key) == expected
    else
      true
    end
  end

  # ── Germany checksum helpers ─────────────────────────────────────────
  # DE: iterative mod-11/mod-10 algorithm over the first 8 digits; the
  # 9th digit is the expected check digit.
  # Ported from valvat/lib/valvat/checksum/de.rb
  defp de_checksum?(<<body::binary-size(8), check::binary-size(1)>>) do
    figures = digits(body)

    prod =
      Enum.reduce(figures, 10, fn fig, prod ->
        sum =
          case rem(prod + fig, 10) do
            0 -> 10
            other -> other
          end

        rem(2 * sum, 11)
      end)

    chk =
      case 11 - prod do
        10 -> 0
        other -> other
      end

    chk == String.to_integer(check)
  end

  # ── Netherlands checksum helpers ─────────────────────────────────────
  # NL: standard check is a weighted sum of the first 8 digits (weights
  # 9..2 descending) compared to the 9th digit modulo 11. A secondary
  # mod-97 check over the full string with letters mapped A=10..Z=35
  # (and the "NL" prefix prepended, as in valvat) accepts numbers that
  # fail the standard check but are still issued by the Dutch tax
  # authority — this matches valvat's `Checksum::NL#validate` semantics.
  # Ported from valvat/lib/valvat/checksum/nl.rb
  defp nl_checksum?(<<body::binary-size(9), _branch::binary-size(3)>> = number) do
    nl_standard_checksum?(body) or nl_mod97_checksum?(number)
  end

  defp nl_standard_checksum?(<<body::binary-size(8), check::binary-size(1)>>) do
    sum = weighted_sum(digits(body), [9, 8, 7, 6, 5, 4, 3, 2])
    rem(sum, 11) == String.to_integer(check)
  end

  defp nl_mod97_checksum?(number) do
    mapped =
      for <<c <- "NL" <> number>>, into: "" do
        case c do
          c when c in ?0..?9 -> <<c>>
          c when c in ?A..?Z -> Integer.to_string(c - 55)
        end
      end

    rem(String.to_integer(mapped), 97) == 1
  end

  # ── Austria checksum helpers ─────────────────────────────────────────
  # AT: strip the leading "U"; weight the first 7 digits by (1,2,1,2,1,2,1),
  # sum the digits of each weighted product (Luhn-style), subtract from
  # 96 and take the last decimal digit — must equal the 8th digit.
  # Ported from valvat/lib/valvat/checksum/at.rb
  defp at_checksum?(<<"U", body::binary-size(7), check::binary-size(1)>>) do
    sum = weighted_sum(digits(body), [1, 2, 1, 2, 1, 2, 1], &digit_sum/1)
    chk = Integer.mod(96 - sum, 10)
    chk == String.to_integer(check)
  end

  # ── Belgium checksum helpers ─────────────────────────────────────────
  # BE: 10 digits starting with 0; the first 8 digits form a number whose
  # `97 - n mod 97` equals the last 2 digits.
  # Ported from valvat/lib/valvat/checksum/be.rb
  defp be_checksum?(<<body::binary-size(8), check::binary-size(2)>>) do
    expected = 97 - rem(String.to_integer(body), 97)
    expected == String.to_integer(check)
  end

  # ── Ireland checksum helpers ─────────────────────────────────────────
  # IE: two accepted formats, both reduce to the new 8- or 9-char form
  # `\d{7}[A-W][A-W]?`. Algorithm: weighted sum of the 7 leading digits
  # (weights 8..2 descending after reversal → fig * (i + 2)); if a 9th
  # trailing letter is present, add CHARS.index(letter) * 9. Total mod 23
  # indexes into "WABCDEFGHIJKLMNOPQRSTUV" — must equal the 8th char.
  # Ported from valvat/lib/valvat/checksum/ie.rb
  @ie_chars "WABCDEFGHIJKLMNOPQRSTUV"

  defp ie_checksum?(number) do
    {body_digits, check_char, trailing} =
      case number do
        <<d::binary-size(7), c::binary-size(1)>> -> {d, c, nil}
        <<d::binary-size(7), c::binary-size(1), t::binary-size(1)>> -> {d, c, t}
      end

    sum = weighted_sum(digits(body_digits), [8, 7, 6, 5, 4, 3, 2])

    total =
      case trailing do
        nil -> sum
        char -> sum + ie_char_index(char) * 9
      end

    rem(total, 23) == ie_char_index(check_char)
  end

  defp ie_char_index(char) do
    case :binary.match(@ie_chars, char) do
      {index, _length} -> index
      :nomatch -> 0
    end
  end

  # Convert IE old format (\d[A-Z*+]\d{5}[A-W]) to new format by moving the
  # leading digit to position 7 and prepending "0".
  defp ie_old_to_new(
         <<first::binary-size(1), _second::binary-size(1), middle::binary-size(5),
           last::binary-size(1)>>
       ) do
    "0" <> middle <> first <> last
  end

  # ── Luxembourg checksum helpers ──────────────────────────────────────
  # LU: 8 digits; the first 6 as an integer mod 89 must equal the last 2.
  # Ported from valvat/lib/valvat/checksum/lu.rb
  defp lu_checksum?(<<body::binary-size(6), check::binary-size(2)>>) do
    rem(String.to_integer(body), 89) == String.to_integer(check)
  end

  # ── Italy checksum helpers ───────────────────────────────────────────
  # IT (Partita IVA): 11 digits. The first 7 digits must not all be zero,
  # the 3-digit office code at positions 7..9 must be 001..100 or one of
  # {120, 121, 999}, and the full 11-digit number must satisfy the Luhn
  # checksum (rightmost digit is the check).
  # Ported from valvat/lib/valvat/checksum/it.rb
  defp it_checksum?(
         <<body7::binary-size(7), office::binary-size(3), _check::binary-size(1)>> = number
       ) do
    office_int = String.to_integer(office)

    valid_office? =
      (office_int >= 1 and office_int <= 100) or office_int in [120, 121, 999]

    body7 != "0000000" and valid_office? and luhn?(number)
  end

  # ── Portugal checksum helpers ────────────────────────────────────────
  # PT: 9 digits, first digit non-zero. Weighted sum over the first 8
  # digits with weights 9..2 descending; check = (11 - s mod 11) mod 11
  # mod 10 — so when (s mod 11) is 0 or 1 the check is 0.
  # Ported from valvat/lib/valvat/checksum/pt.rb
  defp pt_checksum?(<<first::binary-size(1), _rest::binary>>) when first == "0", do: false

  defp pt_checksum?(<<body::binary-size(8), check::binary-size(1)>>) do
    sum = weighted_sum(digits(body), [9, 8, 7, 6, 5, 4, 3, 2])
    expected = rem(rem(11 - rem(sum, 11), 11), 10)
    expected == String.to_integer(check)
  end

  # ── Denmark checksum helpers ─────────────────────────────────────────
  # DK: 8 digits; weighted sum with weights [2, 7, 6, 5, 4, 3, 2, 1]
  # (the final weight applies to the check digit itself); sum mod 11 == 0.
  # Ported from valvat/lib/valvat/checksum/dk.rb
  defp dk_checksum?(number) do
    sum = weighted_sum(digits(number), [2, 7, 6, 5, 4, 3, 2, 1])
    rem(sum, 11) == 0
  end

  # ── Finland checksum helpers ─────────────────────────────────────────
  # FI: 8 digits; weighted sum over the first 7 digits with weights
  # [7, 9, 10, 5, 8, 4, 2]; check = (11 - sum mod 11), with 11 → 0.
  # When the computed check is 10, no single digit can match → invalid.
  # Ported from valvat/lib/valvat/checksum/fi.rb
  defp fi_checksum?(<<body::binary-size(7), check::binary-size(1)>>) do
    sum = weighted_sum(digits(body), [7, 9, 10, 5, 8, 4, 2])

    expected =
      case 11 - rem(sum, 11) do
        11 -> 0
        other -> other
      end

    expected < 10 and expected == String.to_integer(check)
  end

  # ── Sweden checksum helpers ──────────────────────────────────────────
  # SE: 12 digits ending in "01"; Luhn-style sum over the first 10 digits
  # (digit-sum of each figure × alternating 1/2 weight from the rightmost
  # position) must be ≡ 0 mod 10. The trailing "01" is the serial-number
  # suffix and is enforced by the regex.
  # Ported from valvat/lib/valvat/checksum/se.rb
  defp se_checksum?(<<body::binary-size(10), _suffix::binary-size(2)>>) do
    luhn?(body)
  end

  # ── Estonia checksum helpers ─────────────────────────────────────────
  # EE: 9 digits; weighted sum over all 9 digits with weights
  # [3, 7, 1, 3, 7, 1, 3, 7, 1] must be ≡ 0 mod 10. Equivalent to valvat's
  # formulation, which weights the first 8 figures by [7, 3, 1, 7, 3, 1, 7, 3]
  # and computes the check digit as `ceil(sum/10) * 10 - sum`.
  # Ported from valvat/lib/valvat/checksum/ee.rb
  defp ee_checksum?(number) do
    sum = weighted_sum(digits(number), [3, 7, 1, 3, 7, 1, 3, 7, 1])
    rem(sum, 10) == 0
  end

  # ── Poland checksum helpers ──────────────────────────────────────────
  # PL: 10 digits; weighted sum over the first 9 digits with weights
  # [6, 5, 7, 2, 3, 4, 5, 6, 7]; check = sum mod 11. When the computed
  # check is 10, no single digit can match → invalid.
  # Ported from valvat/lib/valvat/checksum/pl.rb
  defp pl_checksum?(<<body::binary-size(9), check::binary-size(1)>>) do
    sum = weighted_sum(digits(body), [6, 5, 7, 2, 3, 4, 5, 6, 7])
    expected = rem(sum, 11)
    expected < 10 and expected == String.to_integer(check)
  end

  # ── Croatia checksum helpers ─────────────────────────────────────────
  # HR: 11 digits; ISO 7064 MOD 11-10 algorithm. Initialize p = 10; for
  # each of the first 10 digits, s = (digit + p) mod 10 (if 0, set s = 10),
  # then p = (s * 2) mod 11. Check digit = (11 - p) mod 10.
  # Ported from valvat/lib/valvat/checksum/hr.rb
  defp hr_checksum?(<<body::binary-size(10), check::binary-size(1)>>) do
    product =
      digits(body)
      |> Enum.reduce(10, fn d, p ->
        s =
          case rem(d + p, 10) do
            0 -> 10
            other -> other
          end

        rem(s * 2, 11)
      end)

    expected = rem(11 - product, 10)
    expected == String.to_integer(check)
  end

  # ── Hungary checksum helpers ─────────────────────────────────────────
  # HU: 8 digits; weighted sum over the first 7 digits with weights
  # [9, 7, 3, 1, 9, 7, 3]; check = (10 - sum mod 10) mod 10.
  # Ported from valvat/lib/valvat/checksum/hu.rb
  defp hu_checksum?(<<body::binary-size(7), check::binary-size(1)>>) do
    sum = weighted_sum(digits(body), [9, 7, 3, 1, 9, 7, 3])
    expected = rem(10 - rem(sum, 10), 10)
    expected == String.to_integer(check)
  end

  # ── Slovenia checksum helpers ────────────────────────────────────────
  # SI: 8 digits; the 7-digit body (as an integer) must exceed 999_999.
  # Weighted sum over the first 7 digits with weights [8, 7, 6, 5, 4, 3, 2];
  # check = (11 - sum mod 11), with 10 → 0 and 11 (sum mod 11 == 0) → invalid.
  # Ported from valvat/lib/valvat/checksum/si.rb
  defp si_checksum?(<<body::binary-size(7), check::binary-size(1)>>) do
    if String.to_integer(body) <= 999_999 do
      false
    else
      sum = weighted_sum(digits(body), [8, 7, 6, 5, 4, 3, 2])

      expected =
        case 11 - rem(sum, 11) do
          10 -> 0
          11 -> :invalid
          other -> other
        end

      expected != :invalid and expected == String.to_integer(check)
    end
  end

  # ── Slovakia checksum helpers ────────────────────────────────────────
  # SK: 10 digits; the number as an integer must be divisible by 11.
  # https://en.wikipedia.org/wiki/VAT_identification_number
  defp sk_checksum?(number) do
    rem(String.to_integer(number), 11) == 0
  end

  # ── Romania checksum helper ──────────────────────────────────────────
  # https://ro.wikipedia.org/wiki/Cod_de_identificare_fiscal%C4%83
  # 2..10 digits; left-pad the body (number minus check) to 9 digits and
  # apply weights [7, 5, 3, 2, 1, 7, 5, 3, 2]. Check = (S * 10) mod 11,
  # with 10 mapped to 0.
  defp ro_checksum?(number) do
    {body, <<check::binary-size(1)>>} = String.split_at(number, byte_size(number) - 1)
    padded = String.pad_leading(body, 9, "0")
    weights = [7, 5, 3, 2, 1, 7, 5, 3, 2]
    sum = weighted_sum(digits(padded), weights)

    expected =
      case rem(sum * 10, 11) do
        10 -> 0
        other -> other
      end

    expected == String.to_integer(check)
  end

  # ── Greece checksum helper ───────────────────────────────────────────
  # https://www.aade.gr/en/myaadelive-tax-identification-number-afm-password
  # 9 digits; the first 8 are weighted by descending powers of 2
  # [256, 128, 64, 32, 16, 8, 4, 2]; expected check = (S mod 11) mod 10
  # (so when S mod 11 == 10 the expected check is 0).
  defp el_checksum?(<<body::binary-size(8), check::binary-size(1)>>) do
    sum = weighted_sum(digits(body), [256, 128, 64, 32, 16, 8, 4, 2])
    expected = rem(rem(sum, 11), 10)
    expected == String.to_integer(check)
  end

  # ── Malta checksum helper ────────────────────────────────────────────
  # https://cfr.gov.mt/en/vat/general_information/Pages/default.aspx
  # 8 digits; the first 6 are weighted by [3, 4, 6, 7, 8, 9]; the
  # expected check pair is `37 - (S mod 37)`, which falls in [1, 37].
  # When S mod 37 == 0 the expected check pair is 37 (d7=3, d8=7).
  defp mt_checksum?(<<body::binary-size(6), check::binary-size(2)>>) do
    sum = weighted_sum(digits(body), [3, 4, 6, 7, 8, 9])
    expected = 37 - rem(sum, 37)
    expected == String.to_integer(check)
  end

  # ── Cyprus checksum helper ───────────────────────────────────────────
  # https://www.mof.gov.cy/mof/tax/taxdep.nsf/page86_en/page86_en?opendocument=
  # 8 digits + 1 letter. Numbers starting with "12" are reserved/invalid.
  # Odd-position digits (d1, d3, d5, d7) map through a lookup table;
  # even-position digits (d2, d4, d6, d8) contribute their raw value.
  # Expected check letter = 'A' + ((S_odd + S_even) mod 26).
  @cy_odd_table %{
    0 => 1,
    1 => 0,
    2 => 5,
    3 => 7,
    4 => 9,
    5 => 13,
    6 => 15,
    7 => 17,
    8 => 19,
    9 => 21
  }

  defp cy_checksum?(<<"12", _rest::binary>>), do: false

  defp cy_checksum?(<<body::binary-size(8), check::binary-size(1)>>) do
    [d1, d2, d3, d4, d5, d6, d7, d8] = digits(body)
    s_odd = @cy_odd_table[d1] + @cy_odd_table[d3] + @cy_odd_table[d5] + @cy_odd_table[d7]
    s_even = d2 + d4 + d6 + d8
    total = Integer.mod(s_odd + s_even, 26)
    check == <<65 + total>>
  end

  # ── Lithuania checksum helper ────────────────────────────────────────
  # https://www.vmi.lt
  # Two variants, both with a two-pass mod-11 algorithm. The 8th digit of
  # the 9-digit form (resp. the 11th digit of the 12-digit form) must be
  # `1` — this is part of the validation contract.
  defp lt_checksum?(<<body::binary-size(8), check::binary-size(1)>>) do
    ds = digits(body)
    d8 = Enum.at(ds, 7)
    d8 == 1 and lt_two_pass?(ds, [1, 2, 3, 4, 5, 6, 7, 8], [3, 4, 5, 6, 7, 8, 9, 1], check)
  end

  defp lt_checksum?(<<body::binary-size(11), check::binary-size(1)>>) do
    ds = digits(body)
    d11 = Enum.at(ds, 10)

    d11 == 1 and
      lt_two_pass?(
        ds,
        [1, 2, 3, 4, 5, 6, 7, 8, 9, 1, 2],
        [3, 4, 5, 6, 7, 8, 9, 1, 2, 3, 4],
        check
      )
  end

  defp lt_two_pass?(ds, weights1, weights2, check) do
    r1 = rem(weighted_sum(ds, weights1), 11)

    expected =
      if r1 != 10 do
        r1
      else
        r2 = rem(weighted_sum(ds, weights2), 11)
        rem(r2, 10)
      end

    expected == String.to_integer(check)
  end

  # ── Bulgaria checksum helper ─────────────────────────────────────────
  # https://www.registryagency.bg/bg/registri/registar-bulstat/
  # 9-digit form is the EIK (legal entity) BULSTAT algorithm. 10-digit
  # form has three variants in the underlying spec (EGN for individuals,
  # LNCh for foreigners, miscellaneous); since we can only discriminate
  # by length, we accept the number when either the EGN or the
  # miscellaneous formula matches. LNCh is intentionally not implemented.
  defp bg_checksum?(<<body::binary-size(8), check::binary-size(1)>>) do
    ds = digits(body)
    bg_two_pass?(ds, [1, 2, 3, 4, 5, 6, 7, 8], [3, 4, 5, 6, 7, 8, 9, 10], check)
  end

  defp bg_checksum?(<<body::binary-size(9), check::binary-size(1)>>) do
    ds = digits(body)
    check_int = String.to_integer(check)
    bg_egn?(ds, check_int) or bg_misc?(ds, check_int)
  end

  defp bg_two_pass?(ds, weights1, weights2, check) do
    c1 = rem(weighted_sum(ds, weights1), 11)

    expected =
      if c1 != 10 do
        c1
      else
        c2 = rem(weighted_sum(ds, weights2), 11)
        if c2 == 10, do: 0, else: c2
      end

    expected == String.to_integer(check)
  end

  defp bg_egn?(ds, check_int) do
    c = rem(weighted_sum(ds, [2, 4, 8, 5, 10, 9, 7, 3, 6]), 11)
    expected = if c == 10, do: 0, else: c
    expected == check_int
  end

  defp bg_misc?(ds, check_int) do
    c = 11 - rem(weighted_sum(ds, [4, 3, 2, 7, 6, 5, 4, 3, 2]), 11)

    case c do
      11 -> check_int == 0
      10 -> false
      other -> other == check_int
    end
  end

  # ── Czech Republic checksum helper ───────────────────────────────────
  # https://adisspr.mfcr.cz/dpr/DphReg
  # Three variants by length:
  #   * 8 digits — legal entity (IČO): weighted sum [8..2] mod 11 with
  #     case-by-case mapping; (sum mod 11) == 10 is treated as invalid.
  #   * 9 digits — uncommon special form; regex-only (no documented
  #     checksum suitable for general-purpose validation).
  #   * 10 digits — rodné číslo (personal): the full integer divisible by
  #     11. A historical exception exists for numbers issued 1954-1985
  #     (mod-11 == 10 then treated as valid via a secondary check); not
  #     implemented — sources disagree on details and the simple rule
  #     covers modern numbers.
  defp cz_checksum?(<<body::binary-size(7), check::binary-size(1)>>) do
    sum = weighted_sum(digits(body), [8, 7, 6, 5, 4, 3, 2])
    r = rem(sum, 11)

    expected =
      case r do
        0 -> 1
        1 -> 0
        10 -> :invalid
        other -> 11 - other
      end

    expected != :invalid and expected == String.to_integer(check)
  end

  defp cz_checksum?(<<_::binary-size(9)>>), do: true

  defp cz_checksum?(<<_::binary-size(10)>> = number) do
    rem(String.to_integer(number), 11) == 0
  end

  # ── Latvia checksum helper ───────────────────────────────────────────
  # https://www.vid.gov.lv/en/value-added-tax
  # Two branches discriminated by the first digit:
  #   * d1 > 3 — legal entity. Weighted sum, expected check derived from
  #     `(3 - S mod 11) mod 11`; if the result is 10 the number is invalid
  #     (no single digit can match).
  #   * d1 ∈ {0,1,2,3} — natural person (personas kods). The "32" prefix
  #     identifies post-2017 personal codes without a birth-date encoding;
  #     these are validated by structure (regex match) only, mirroring the
  #     practice in cross-validated open implementations.
  defp lv_checksum?(<<"32", _rest::binary>>), do: true

  defp lv_checksum?(<<body::binary-size(10), check::binary-size(1)>> = number) do
    <<first::utf8, _rest::binary>> = number

    if first - ?0 > 3,
      do: lv_legal_entity?(body, check),
      else: lv_natural_person?(body, check)
  end

  defp lv_legal_entity?(body, check) do
    sum = weighted_sum(digits(body), [9, 1, 4, 8, 3, 10, 2, 5, 7, 6])
    expected = Integer.mod(3 - rem(sum, 11), 11)
    expected != 10 and expected == String.to_integer(check)
  end

  defp lv_natural_person?(body, check) do
    sum = weighted_sum(digits(body), [1, 6, 3, 7, 9, 10, 5, 8, 4, 2])
    expected = rem(Integer.mod(1101 - sum, 11), 10)
    expected == String.to_integer(check)
  end
end
