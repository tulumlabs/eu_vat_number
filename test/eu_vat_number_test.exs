defmodule EuVatNumberTest do
  use ExUnit.Case, async: true

  doctest EuVatNumber

  describe "es_natural_person?/1" do
    test "accepts a DNI and a NIE" do
      assert EuVatNumber.es_natural_person?("12345678Z")
      assert EuVatNumber.es_natural_person?("X1234567L")
    end

    test "accepts a NIF that starts with K, L or M" do
      for n <- ~w(K1234567L L1234567L M1234567L) do
        assert EuVatNumber.es_natural_person?(n), "expected #{n} to be a natural person's NIF"
      end
    end

    test "refuses a CIF, even with a valid check digit" do
      assert EuVatNumber.valid?(:ES, "B87654323")
      refute EuVatNumber.es_natural_person?("B87654323")
    end

    test "refuses a DNI or a NIE with the wrong check letter" do
      refute EuVatNumber.es_natural_person?("12345678A")
      refute EuVatNumber.es_natural_person?("X1234567A")
    end
  end

  describe "valid?/2 — API behavior" do
    test "returns false for an unknown VIES code" do
      refute EuVatNumber.valid?(:XI, "123456789")
      refute EuVatNumber.valid?(:GR, "123456789")
      refute EuVatNumber.valid?(:US, "anything")
    end

    test "returns false for an empty string" do
      refute EuVatNumber.valid?(:ES, "")
    end

    # apply/3 hides the wrong argument types from the compiler, which would
    # otherwise fail --warnings-as-errors.
    test "raises FunctionClauseError for a nil number" do
      # credo:disable-for-next-line Credo.Check.Refactor.Apply
      assert_raise FunctionClauseError, fn -> apply(EuVatNumber, :valid?, [:ES, nil]) end
    end

    test "raises FunctionClauseError for a non-atom code" do
      # credo:disable-for-next-line Credo.Check.Refactor.Apply
      assert_raise FunctionClauseError, fn -> apply(EuVatNumber, :valid?, ["ES", "12345678Z"]) end
    end
  end

  describe "supported_codes/0" do
    test "returns exactly the 27 EU VIES codes" do
      codes = EuVatNumber.supported_codes()
      assert length(codes) == 27
      assert :EL in codes
      assert :ES in codes
      refute :GR in codes
      refute :XI in codes
    end

    test "contains every code referenced in valid?/2" do
      for code <- EuVatNumber.supported_codes() do
        assert is_boolean(EuVatNumber.valid?(code, "x")),
               "expected valid?/2 to handle code #{inspect(code)}"
      end
    end
  end

  describe "generatable_codes/0" do
    test "is a subset of supported_codes/0" do
      assert EuVatNumber.generatable_codes() -- EuVatNumber.supported_codes() == []
    end
  end

  describe "generate/2 — :ES index contract" do
    @nie_letters ~w(X Y Z)
    @entity_letters ~w(A B C D E F G H J N P Q R S U V W)

    @option_sets [[]] ++
                   [[type: :dni], [type: :nie], [type: :natural], [type: :entity]] ++
                   for(l <- @nie_letters, do: [type: :nie, letter: l]) ++
                   for(l <- @entity_letters, do: [type: :entity, letter: l])

    # Index 0, the last index, every block boundary (blocks hold 10^7 or 10^8
    # numbers) and 2_000 random indexes, seeded so a failure repeats.
    defp sample_indexes(size) do
      :rand.seed(:exsss, {1, 2, 3})

      boundaries =
        for b <- 0..div(size, 10_000_000),
            i <- [b * 10_000_000 - 1, b * 10_000_000],
            i in 0..(size - 1)//1,
            do: i

      Enum.uniq([0, size - 1] ++ boundaries ++ for(_ <- 1..2_000, do: :rand.uniform(size) - 1))
    end

    test "every sampled index gives a valid number, distinct per index and repeatable" do
      for options <- @option_sets do
        size = EuVatNumber.space_size(:ES, options)
        indexes = sample_indexes(size)
        numbers = Enum.map(indexes, &EuVatNumber.generate(:ES, [index: &1] ++ options))

        for n <- numbers do
          assert EuVatNumber.valid?(:ES, n), "#{inspect(options)} gave invalid #{n}"
        end

        assert length(Enum.uniq(numbers)) == length(indexes),
               "#{inspect(options)} gave the same number for different indexes"

        assert numbers == Enum.map(indexes, &EuVatNumber.generate(:ES, [index: &1] ++ options))
      end
    end

    test "natural numbers are natural persons' NIFs and entity numbers are not" do
      for options <- @option_sets,
          index <- sample_indexes(EuVatNumber.space_size(:ES, options)) do
        n = EuVatNumber.generate(:ES, [index: index] ++ options)

        case options[:type] do
          type when type in [:dni, :nie, :natural] -> assert EuVatNumber.es_natural_person?(n)
          :entity -> refute EuVatNumber.es_natural_person?(n)
          nil -> :ok
        end
      end
    end

    test "matches the README's examples" do
      assert EuVatNumber.generate(:ES, type: :dni, index: 12_345_678) == "12345678Z"
      assert EuVatNumber.generate(:ES, type: :nie, letter: "X", index: 1_234_567) == "X1234567L"

      assert EuVatNumber.generate(:ES, type: :entity, letter: "B", index: 1_234_567) ==
               "B12345674"
    end

    test "space sizes" do
      assert EuVatNumber.space_size(:ES, type: :dni) == 100_000_000
      assert EuVatNumber.space_size(:ES, type: :nie) == 30_000_000
      assert EuVatNumber.space_size(:ES, type: :nie, letter: "Y") == 10_000_000
      assert EuVatNumber.space_size(:ES, type: :natural) == 160_000_000
      assert EuVatNumber.space_size(:ES, type: :entity) == 170_000_000
      assert EuVatNumber.space_size(:ES, type: :entity, letter: "W") == 10_000_000
      assert EuVatNumber.space_size(:ES) == 330_000_000
    end

    test "follows the documented order" do
      gen = &EuVatNumber.generate(:ES, &1)

      assert gen.(type: :dni, index: 0) == "00000000T"
      assert gen.(type: :dni, index: 99_999_999) == "99999999R"

      # Each letter's block is the corresponding slice of the bigger spaces.
      for {letter, k} <- Enum.with_index(@nie_letters), j <- [0, 1_234_567, 9_999_999] do
        expected = gen.(type: :nie, letter: letter, index: j)
        assert gen.(type: :nie, index: k * 10_000_000 + j) == expected
        assert gen.(type: :natural, index: 100_000_000 + k * 10_000_000 + j) == expected
      end

      for {letter, k} <- Enum.with_index(~w(K L M)), j <- [0, 1_234_567, 9_999_999] do
        number = gen.(type: :natural, index: 130_000_000 + k * 10_000_000 + j)
        assert number == letter <> String.pad_leading("#{j}", 7, "0") <> String.last(number)
      end

      for {letter, k} <- Enum.with_index(@entity_letters), j <- [0, 1_234_567, 9_999_999] do
        expected = gen.(type: :entity, letter: letter, index: j)
        assert String.slice(expected, 0, 8) == letter <> String.pad_leading("#{j}", 7, "0")
        assert gen.(type: :entity, index: k * 10_000_000 + j) == expected
        assert gen.(index: 160_000_000 + k * 10_000_000 + j) == expected
      end

      for i <- [0, 12_345_678, 99_999_999] do
        assert gen.(type: :natural, index: i) == gen.(type: :dni, index: i)
      end

      for i <- [0, 12_345_678, 100_000_000, 159_999_999] do
        assert gen.(index: i) == gen.(type: :natural, index: i)
      end
    end

    test "an entity whose control may be a digit or a letter gets the digit" do
      for letter <- @entity_letters, j <- [0, 1_234_567, 7_654_321, 9_999_999] do
        control = String.last(EuVatNumber.generate(:ES, type: :entity, letter: letter, index: j))
        digit? = control =~ ~r/^\d$/
        assert digit? == letter not in ~w(N P Q R S W), "#{letter} got control #{control}"
      end
    end

    test "without :index, draws from :rand, so a seed repeats the run" do
      run = fn ->
        :rand.seed(:exsss, {4, 5, 6})
        for options <- @option_sets, do: EuVatNumber.generate(:ES, options)
      end

      numbers = run.()
      assert numbers == run.()
      assert Enum.all?(numbers, &EuVatNumber.valid?(:ES, &1))
    end
  end

  describe "generate/2 and space_size/2 — errors" do
    test "an index outside the space or not an integer raises" do
      for options <- [[], [type: :dni], [type: :entity, letter: "B"]] do
        size = EuVatNumber.space_size(:ES, options)

        for index <- [-1, size, 1.0, "0", nil] do
          assert_raise ArgumentError, fn ->
            EuVatNumber.generate(:ES, [index: index] ++ options)
          end
        end
      end
    end

    test "an unknown option or type raises" do
      assert_raise ArgumentError, fn -> EuVatNumber.generate(:ES, kind: :dni) end
      assert_raise ArgumentError, fn -> EuVatNumber.generate(:ES, type: :cif) end
      assert_raise ArgumentError, fn -> EuVatNumber.space_size(:ES, index: 0) end
      assert_raise ArgumentError, fn -> EuVatNumber.space_size(:ES, type: :person) end
    end

    test "a bad letter or a letter on a type without letters raises" do
      for options <- [
            [type: :nie, letter: "K"],
            [type: :nie, letter: "x"],
            [type: :entity, letter: "I"],
            [type: :entity, letter: "X"],
            [type: :entity, letter: :B],
            [type: :dni, letter: "X"],
            [type: :natural, letter: "K"],
            [letter: "B"]
          ] do
        assert_raise ArgumentError, fn -> EuVatNumber.generate(:ES, options) end
        assert_raise ArgumentError, fn -> EuVatNumber.space_size(:ES, options) end
      end
    end

    test "a country without a generator raises" do
      for code <- [:DE, :GR, :XX] do
        assert_raise ArgumentError, ~r/no generator/, fn -> EuVatNumber.generate(code) end
        assert_raise ArgumentError, ~r/no generator/, fn -> EuVatNumber.space_size(code) end
      end
    end
  end

  describe "valid?/2 — :ES DNI" do
    test "accepts valid DNIs" do
      for n <- ~w(12345678Z 00000000T 99999999R 00000010X) do
        assert EuVatNumber.valid?(:ES, n), "expected #{n} to be a valid DNI"
      end
    end

    test "rejects DNIs with wrong control letter" do
      for n <- ~w(12345678A 00000000A 99999999A) do
        refute EuVatNumber.valid?(:ES, n), "expected #{n} to be an invalid DNI"
      end
    end

    test "rejects DNIs with wrong shape" do
      refute EuVatNumber.valid?(:ES, "1234567Z")
      refute EuVatNumber.valid?(:ES, "123456789Z")
      refute EuVatNumber.valid?(:ES, "12345678z")
      refute EuVatNumber.valid?(:ES, "1234567XZ")
    end
  end

  describe "valid?/2 — :ES NIE" do
    test "accepts valid NIEs starting with X, Y, Z" do
      for n <- ~w(X1234567L Y1234567X Z1234567R) do
        assert EuVatNumber.valid?(:ES, n), "expected #{n} to be a valid NIE"
      end
    end

    test "rejects NIEs with wrong control letter" do
      for n <- ~w(X1234567A Y1234567A Z1234567A) do
        refute EuVatNumber.valid?(:ES, n)
      end
    end

    test "rejects NIEs with leading letter outside X/Y/Z" do
      refute EuVatNumber.valid?(:ES, "W1234567Z")
      refute EuVatNumber.valid?(:ES, "A1234567Z")
    end
  end

  describe "valid?/2 — :ES NIF K, L and M" do
    # AEAT applies the DNI letter to the 7 digits after K, L or M, which add
    # no weight: 1234567 mod 23 = 19 → L, 0 mod 23 = 0 → T.
    test "accepts the DNI letter over the 7 digits" do
      for n <- ~w(K1234567L L1234567L M1234567L K0000000T L0000000T M0000000T) do
        assert EuVatNumber.valid?(:ES, n), "expected #{n} to be a valid NIF"
      end
    end

    test "rejects a wrong letter" do
      for n <- ~w(K1234567A L1234567A M1234567A) do
        refute EuVatNumber.valid?(:ES, n), "expected #{n} to be an invalid NIF"
      end
    end

    test "rejects an entity's check character" do
      # D is the CIF letter for body 1234567 (see P1234567D below).
      for n <- ~w(K1234567D L1234567D M1234567D) do
        refute EuVatNumber.valid?(:ES, n), "expected #{n} to be an invalid NIF"
      end
    end

    test "gives K, L and M no weight, unlike a NIE's Y" do
      # Y1234567X is a valid NIE: Y weighs 1, so 11234567 mod 23 = 10 → X.
      refute EuVatNumber.valid?(:ES, "K1234567X")
    end

    test "rejects a digit as check character or a wrong length" do
      for n <- ~w(K12345670 K123456L K12345678L k1234567L) do
        refute EuVatNumber.valid?(:ES, n), "expected #{n} to be an invalid NIF"
      end
    end
  end

  describe "valid?/2 — :ES CIF" do
    test "accepts valid CIFs with numeric control" do
      for n <- ~w(A58818501 B12345674) do
        assert EuVatNumber.valid?(:ES, n), "expected #{n} to be a valid CIF"
      end
    end

    test "accepts valid CIFs with letter control" do
      for n <- ~w(P1234567D Q1234567D) do
        assert EuVatNumber.valid?(:ES, n), "expected #{n} to be a valid CIF"
      end
    end

    test "rejects CIFs with wrong control character" do
      refute EuVatNumber.valid?(:ES, "A58818500")
      refute EuVatNumber.valid?(:ES, "P1234567Z")
    end

    test "rejects CIFs whose first letter is not a valid org code" do
      refute EuVatNumber.valid?(:ES, "I1234567A")
      refute EuVatNumber.valid?(:ES, "O1234567A")
    end
  end

  describe "valid?/2 — :FR" do
    # Fixtures sourced from valvat's fr_spec.rb:
    # https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/fr_spec.rb
    test "accepts valid old-format VAT numbers (numeric key)" do
      # SIREN 528551658, key = (12 + 3 * (528551658 mod 97)) mod 97 = 60
      assert EuVatNumber.valid?(:FR, "60528551658")
      # SIREN 820567501, key = (12 + 3 * (820567501 mod 97)) mod 97 = 43
      assert EuVatNumber.valid?(:FR, "43820567501")
    end

    test "accepts new-format VAT numbers (alphabetic key, regex only)" do
      assert EuVatNumber.valid?(:FR, "K7399859412")
      assert EuVatNumber.valid?(:FR, "1A123456789")
    end

    test "rejects old-format numbers with wrong key" do
      refute EuVatNumber.valid?(:FR, "00528551658")
      refute EuVatNumber.valid?(:FR, "99820567501")
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:FR, "6052855165")
      refute EuVatNumber.valid?(:FR, "605285516588")
      refute EuVatNumber.valid?(:FR, "abc60528551658")
    end
  end

  describe "valid?/2 — :DE" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/de_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(280857971 281381706 283108332 813622378 813628528 814178359 811907980) do
        assert EuVatNumber.valid?(:DE, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(280857917 281381760 283108323) do
        refute EuVatNumber.valid?(:DE, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:DE, "28085797")
      refute EuVatNumber.valid?(:DE, "2808579711")
      refute EuVatNumber.valid?(:DE, "28085797A")
    end
  end

  describe "valid?/2 — :NL" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/nl_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(123456782B12 802549391B01 808661863B01 820893559B01) do
        assert EuVatNumber.valid?(:NL, n), "expected #{n} to be valid"
      end
    end

    test "accepts valid numbers via the mod-97 fallback" do
      # These fail the standard weighted-sum check but pass the mod-97
      # check over the full string (with letters mapped A=10..Z=35).
      for n <- ~w(000099998B57 123456789B13) do
        assert EuVatNumber.valid?(:NL, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      for n <- ~w(123456712B82 802549318B91 808661831B61) do
        refute EuVatNumber.valid?(:NL, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:NL, "123456782B1")
      refute EuVatNumber.valid?(:NL, "123456782B123")
      refute EuVatNumber.valid?(:NL, "12345678AB12")
    end
  end

  describe "valid?/2 — :AT" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/at_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(U13585627 U66059506 U42403001) do
        assert EuVatNumber.valid?(:AT, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture bumps the check digit of a known-valid number by one.
      for n <- ~w(U13585628 U66059507 U42403002) do
        refute EuVatNumber.valid?(:AT, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:AT, "U1358562")
      refute EuVatNumber.valid?(:AT, "U135856270")
      refute EuVatNumber.valid?(:AT, "13585627")
    end
  end

  describe "valid?/2 — :BE" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/be_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(0123456749 0136695962 0817331995) do
        assert EuVatNumber.valid?(:BE, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(0123456794 0136695926 0817331959) do
        refute EuVatNumber.valid?(:BE, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:BE, "123456749")
      refute EuVatNumber.valid?(:BE, "01234567499")
      refute EuVatNumber.valid?(:BE, "1123456749")
    end
  end

  describe "valid?/2 — :IE" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/ie_spec.rb
    test "accepts valid new-format numbers (8 chars)" do
      for n <- ~w(8473625E 0123459N) do
        assert EuVatNumber.valid?(:IE, n), "expected #{n} to be valid"
      end
    end

    test "accepts valid old-format numbers (8 chars with letter at pos 1)" do
      assert EuVatNumber.valid?(:IE, "9B12345N")
    end

    test "accepts valid new-format numbers with trailing letter (9 chars)" do
      for n <- ~w(1113571MH 2973912UH 2974611LH 3214048CH) do
        assert EuVatNumber.valid?(:IE, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two characters before the final digit of
      # a known-valid number, matching valvat's spec pattern.
      for n <- ~w(8473652E 1113517MH 2973921UH) do
        refute EuVatNumber.valid?(:IE, n), "expected #{n} to be invalid"
      end
    end

    test "rejects all-zero bodies with wrong check letter" do
      refute EuVatNumber.valid?(:IE, "0000000XX")
      refute EuVatNumber.valid?(:IE, "0000000AZ")
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:IE, "847362E")
      refute EuVatNumber.valid?(:IE, "8473625EEE")
      refute EuVatNumber.valid?(:IE, "8473625e")
    end
  end

  describe "valid?/2 — :IT" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/it_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(12345670785 01897810162 00197200132 02762750210 00146089990) do
        assert EuVatNumber.valid?(:IT, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(12345670758 01897810126 00197200123) do
        refute EuVatNumber.valid?(:IT, n), "expected #{n} to be invalid"
      end
    end

    test "rejects numbers with invalid office code (positions 7..9)" do
      # Office code "178" is outside the valid 001..100 / {120, 121, 999} set.
      # The 11-digit Luhn checksum still passes, isolating the office check.
      refute EuVatNumber.valid?(:IT, "12345671783")
    end

    test "rejects numbers with first seven digits all zero" do
      refute EuVatNumber.valid?(:IT, "00000000133")
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:IT, "1234567078")
      refute EuVatNumber.valid?(:IT, "123456707851")
      refute EuVatNumber.valid?(:IT, "1234567078A")
    end
  end

  describe "valid?/2 — :PT" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/pt_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(136695973 501413197 503037753 500243590 500100144 502921838) do
        assert EuVatNumber.valid?(:PT, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(136695937 501413179 503037735) do
        refute EuVatNumber.valid?(:PT, n), "expected #{n} to be invalid"
      end
    end

    test "rejects numbers starting with 0" do
      refute EuVatNumber.valid?(:PT, "036695973")
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:PT, "13669597")
      refute EuVatNumber.valid?(:PT, "1366959733")
      refute EuVatNumber.valid?(:PT, "13669597A")
    end
  end

  describe "valid?/2 — :DK" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/dk_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(13585628 61126228 88146328) do
        assert EuVatNumber.valid?(:DK, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(13585682 61126282 88146382) do
        refute EuVatNumber.valid?(:DK, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:DK, "1358562")
      refute EuVatNumber.valid?(:DK, "135856280")
      refute EuVatNumber.valid?(:DK, "1358562A")
    end
  end

  describe "valid?/2 — :FI" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/fi_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(13669598 20584306 01080233) do
        assert EuVatNumber.valid?(:FI, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture reverses the last three digits of a known-valid number.
      for n <- ~w(13669589 20584360 01080332) do
        refute EuVatNumber.valid?(:FI, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:FI, "1366959")
      refute EuVatNumber.valid?(:FI, "136695980")
      refute EuVatNumber.valid?(:FI, "1366959A")
    end
  end

  describe "valid?/2 — :SE" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/se_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(136695975501 556464687401 502052817901 556555952201 556084097601) do
        assert EuVatNumber.valid?(:SE, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture reverses the last three digits of the 10-digit Luhn body.
      for n <- ~w(136695957501 556464678401 502052871901) do
        refute EuVatNumber.valid?(:SE, n), "expected #{n} to be invalid"
      end
    end

    test "rejects numbers whose suffix is not 01" do
      refute EuVatNumber.valid?(:SE, "1366959755 00" |> String.replace(" ", ""))
      refute EuVatNumber.valid?(:SE, "5564646874 02" |> String.replace(" ", ""))
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:SE, "13669597550")
      refute EuVatNumber.valid?(:SE, "1366959755011")
      refute EuVatNumber.valid?(:SE, "13669597550A")
    end
  end

  describe "valid?/2 — :EE" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/ee_spec.rb
    test "accepts valid numbers" do
      # 101234568 and 100207415 are valvat's spec fixtures; 100123450 is an
      # additional fixture derived from the published algorithm.
      for n <- ~w(101234568 100207415 100123450) do
        assert EuVatNumber.valid?(:EE, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # 101234586 / 100207451 swap the last two digits of a valid number;
      # 100123451 bumps the check digit by one (swapping fails for 100123450
      # because the weights at positions 8/9 differ by an exact multiple of 10).
      for n <- ~w(101234586 100207451 100123451) do
        refute EuVatNumber.valid?(:EE, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:EE, "10123456")
      refute EuVatNumber.valid?(:EE, "1012345680")
      refute EuVatNumber.valid?(:EE, "10123456A")
    end
  end

  describe "valid?/2 — :PL" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/pl_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(8567346215 5260211587 9720575348 5272650022) do
        assert EuVatNumber.valid?(:PL, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(8567346251 5260211578 9720575384) do
        refute EuVatNumber.valid?(:PL, n), "expected #{n} to be invalid"
      end
    end

    test "rejects valvat's special-case invalid number" do
      # 8566445330 has check digit 0 but (sum mod 11) == 10 → invalid.
      refute EuVatNumber.valid?(:PL, "8566445330")
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:PL, "856734621")
      refute EuVatNumber.valid?(:PL, "85673462155")
      refute EuVatNumber.valid?(:PL, "856734621A")
    end
  end

  describe "valid?/2 — :HR" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/hr_spec.rb
    test "accepts valid numbers" do
      # 06282943396 and 17099025134 are valvat's spec fixtures; 12345678903
      # is an additional fixture derived from the published algorithm.
      for n <- ~w(06282943396 17099025134 12345678903) do
        assert EuVatNumber.valid?(:HR, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(06282943369 17099025143 12345678930) do
        refute EuVatNumber.valid?(:HR, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:HR, "0628294339")
      refute EuVatNumber.valid?(:HR, "062829433966")
      refute EuVatNumber.valid?(:HR, "0628294339A")
    end
  end

  describe "valid?/2 — :HU" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/hu_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(10672101 13460370 10747759) do
        assert EuVatNumber.valid?(:HU, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number,
      # matching valvat's spec pattern.
      for n <- ~w(10672110 13460307 10747795) do
        refute EuVatNumber.valid?(:HU, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:HU, "1067210")
      refute EuVatNumber.valid?(:HU, "106721010")
      refute EuVatNumber.valid?(:HU, "1067210A")
    end
  end

  describe "valid?/2 — :SI" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/si_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(59082437 51049406 86154575 47431857 22511822 26833921) do
        assert EuVatNumber.valid?(:SI, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(59082473 51049460 86154557) do
        refute EuVatNumber.valid?(:SI, n), "expected #{n} to be invalid"
      end
    end

    test "rejects valvat's special-case invalid numbers" do
      # 11111107 has check digit 7 but sum mod 11 == 0 → expected = 11 (invalid).
      refute EuVatNumber.valid?(:SI, "11111107")
      # 01111108's 7-digit body "0111111" is 111_111, not above 999_999.
      refute EuVatNumber.valid?(:SI, "01111108")
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:SI, "5908243")
      refute EuVatNumber.valid?(:SI, "590824370")
      refute EuVatNumber.valid?(:SI, "5908243A")
    end
  end

  describe "valid?/2 — :SK" do
    # No valvat spec for SK; fixtures are real-world 10-digit SK VAT numbers
    # that satisfy the published rule (integer divisible by 11).
    # https://en.wikipedia.org/wiki/VAT_identification_number#Slovakia
    test "accepts valid numbers" do
      for n <- ~w(2020317068 2022749619 2022210311) do
        assert EuVatNumber.valid?(:SK, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number,
      # producing an integer not divisible by 11.
      for n <- ~w(2020317086 2022749691 2022210331) do
        refute EuVatNumber.valid?(:SK, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:SK, "202031706")
      refute EuVatNumber.valid?(:SK, "20203170680")
      refute EuVatNumber.valid?(:SK, "202031706A")
    end
  end

  describe "valid?/2 — :BG" do
    # Fixtures derived from the published BULSTAT algorithm:
    # https://www.registryagency.bg/bg/registri/registar-bulstat/
    # 9-digit form is the EIK two-pass mod-11 algorithm. 10-digit form
    # has three variants (EGN, LNCh, miscellaneous); we accept any number
    # that passes the EGN or the miscellaneous formula.
    test "accepts valid 9-digit (EIK) numbers" do
      # 175074752 passes pass-1; 000000047 exercises pass-2 (S1 mod 11 == 10).
      for n <- ~w(175074752 000000047 123456786 111111113) do
        assert EuVatNumber.valid?(:BG, n), "expected #{n} to be valid"
      end
    end

    test "accepts valid 10-digit EGN-style numbers" do
      # Last digit = (S mod 11), with 10 mapped to 0.
      for n <- ~w(7505090008 1234567890 1000000002) do
        assert EuVatNumber.valid?(:BG, n), "expected #{n} to be valid"
      end
    end

    test "accepts valid 10-digit miscellaneous-style numbers" do
      # Last digit = 11 - (S mod 11), with 11 mapped to 0.
      for n <- ~w(7505090009 1234567892 1000000007) do
        assert EuVatNumber.valid?(:BG, n), "expected #{n} to be valid"
      end
    end

    test "rejects 9-digit numbers with bad checksum" do
      # Each fixture bumps the check digit of a known-valid number.
      for n <- ~w(175074750 123456780 111111110) do
        refute EuVatNumber.valid?(:BG, n), "expected #{n} to be invalid"
      end
    end

    test "rejects 10-digit numbers that match neither EGN nor miscellaneous" do
      # 750509000 → EGN=8, Misc=9; 987654321 → EGN=2, Misc=1; 100000000 → EGN=2, Misc=7.
      for n <- ~w(7505090001 9876543210 1000000000) do
        refute EuVatNumber.valid?(:BG, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:BG, "12345678")
      refute EuVatNumber.valid?(:BG, "12345678901")
      refute EuVatNumber.valid?(:BG, "12345678A")
    end
  end

  describe "valid?/2 — :CY" do
    # Fixtures: real-world VIES-registered Cypriot companies; check letter
    # derived from the Cyprus Tax Department algorithm.
    test "accepts valid numbers" do
      for n <- ~w(99000230P 10200585J 00123456H) do
        assert EuVatNumber.valid?(:CY, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture bumps the check letter of a known-valid number.
      for n <- ~w(99000230Q 10200585K 00000000A) do
        refute EuVatNumber.valid?(:CY, n), "expected #{n} to be invalid"
      end
    end

    test "rejects numbers in the reserved 12... range" do
      # Numbers beginning with "12" are reserved by the Cyprus Tax
      # Department and are not issued to taxpayers.
      refute EuVatNumber.valid?(:CY, "12345678X")
      refute EuVatNumber.valid?(:CY, "12000000O")
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:CY, "1234567X")
      refute EuVatNumber.valid?(:CY, "123456789X")
      refute EuVatNumber.valid?(:CY, "99000230p")
      refute EuVatNumber.valid?(:CY, "99000230")
    end
  end

  describe "valid?/2 — :CZ" do
    # Fixtures derived from the published IČO and rodné číslo specs:
    # https://adisspr.mfcr.cz/dpr/DphReg
    # 8-digit form is the IČO mod-11 algorithm. 10-digit form is the
    # personal birth code rule (full integer divisible by 11). 9-digit
    # form is a rare special variant accepted by structure only.
    test "accepts valid 8-digit (IČO) numbers" do
      # 25123891: body 2512389 weighted 8..2 sums to 121, 121 mod 11 = 0 → check 1.
      for n <- ~w(25123891 12345679 00000001 11111119) do
        assert EuVatNumber.valid?(:CZ, n), "expected #{n} to be valid"
      end
    end

    test "accepts 9-digit numbers (regex only)" do
      # 9-digit form is rare and has no general-purpose checksum.
      for n <- ~w(123456789 600000000 999999999) do
        assert EuVatNumber.valid?(:CZ, n), "expected #{n} to be valid"
      end
    end

    test "accepts valid 10-digit (rodné číslo) numbers divisible by 11" do
      for n <- ~w(0000000000 1000000001 6000000006 1000000089) do
        assert EuVatNumber.valid?(:CZ, n), "expected #{n} to be valid"
      end
    end

    test "rejects 8-digit numbers with bad checksum" do
      # Each fixture bumps the check digit of a known-valid number.
      for n <- ~w(25123890 12345670 11111111) do
        refute EuVatNumber.valid?(:CZ, n), "expected #{n} to be invalid"
      end
    end

    test "rejects 10-digit numbers not divisible by 11" do
      for n <- ~w(1000000002 6000000005 1234567890) do
        refute EuVatNumber.valid?(:CZ, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:CZ, "1234567")
      refute EuVatNumber.valid?(:CZ, "12345678901")
      refute EuVatNumber.valid?(:CZ, "1234567A")
    end
  end

  describe "valid?/2 — :EL" do
    # Fixtures: AADE-published examples plus derivations from the published
    # weighted-sum algorithm (weights = descending powers of 2; check =
    # (S mod 11) mod 10).
    test "accepts valid numbers" do
      for n <- ~w(094429812 090000045 123456783) do
        assert EuVatNumber.valid?(:EL, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture bumps the check digit of a known-valid number by one.
      for n <- ~w(094429811 090000040 123456780) do
        refute EuVatNumber.valid?(:EL, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:EL, "12345678")
      refute EuVatNumber.valid?(:EL, "1234567890")
      refute EuVatNumber.valid?(:EL, "12345678A")
    end
  end

  describe "valid?/2 — :LT" do
    # Fixtures derived from the published VMI algorithm:
    # https://www.vmi.lt
    # Two variants: 9-digit (legal entity, d8 must be 1) and 12-digit
    # (temporarily registered taxpayer, d11 must be 1). Both use a
    # two-pass mod-11 algorithm.
    test "accepts valid 9-digit numbers (pass 1)" do
      for n <- ~w(119511515 123456715 222222219) do
        assert EuVatNumber.valid?(:LT, n), "expected #{n} to be valid"
      end
    end

    test "accepts a valid 9-digit number that requires pass 2" do
      # Body 00000051 has S1 mod 11 == 10 → falls through to pass 2.
      assert EuVatNumber.valid?(:LT, "000000512")
    end

    test "accepts valid 12-digit numbers (pass 1)" do
      for n <- ~w(100001919118 123456789011 111111111114) do
        assert EuVatNumber.valid?(:LT, n), "expected #{n} to be valid"
      end
    end

    test "accepts a valid 12-digit number that requires pass 2" do
      # Body 00000000081 has S1 mod 11 == 10 → falls through to pass 2.
      assert EuVatNumber.valid?(:LT, "000000000816")
    end

    test "rejects numbers with bad checksum" do
      # Each fixture bumps the check digit of a known-valid number.
      for n <- ~w(119511514 123456714 100001919117 123456789010) do
        refute EuVatNumber.valid?(:LT, n), "expected #{n} to be invalid"
      end
    end

    test "rejects 9-digit numbers whose 8th digit is not 1" do
      # d8 == 1 is a hard precondition of the 9-digit algorithm.
      for n <- ~w(123456785 999999990 111111101) do
        refute EuVatNumber.valid?(:LT, n), "expected #{n} to be invalid"
      end
    end

    test "rejects 12-digit numbers whose 11th digit is not 1" do
      # d11 == 1 is a hard precondition of the 12-digit algorithm.
      for n <- ~w(123456789001 999999999990) do
        refute EuVatNumber.valid?(:LT, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:LT, "12345678")
      refute EuVatNumber.valid?(:LT, "1234567890")
      refute EuVatNumber.valid?(:LT, "12345678901")
      refute EuVatNumber.valid?(:LT, "12345678901A")
    end
  end

  describe "valid?/2 — :LV" do
    # Fixtures derived from the published VID algorithm:
    # https://www.vid.gov.lv/en/value-added-tax
    # Two branches by first digit: legal entity (d1 > 3) uses a weighted
    # sum mod 11 with `(3 - S) mod 11`; natural person (d1 ∈ {0,1,2,3})
    # uses a different weighted sum with `(1101 - S) mod 11 mod 10`.
    # Post-2017 personal codes starting with "32" are validated by
    # structure only (no birth-date encoding).
    test "accepts valid legal-entity numbers (d1 > 3)" do
      for n <- ~w(40000000015 50000000002 40123456783 99999999993) do
        assert EuVatNumber.valid?(:LV, n), "expected #{n} to be valid"
      end
    end

    test "accepts valid natural-person numbers (d1 ∈ {0,1,2,3})" do
      for n <- ~w(01010112343 31129912345 12345678908) do
        assert EuVatNumber.valid?(:LV, n), "expected #{n} to be valid"
      end
    end

    test "accepts any 11-digit number starting with 32 (post-2017 personal code)" do
      for n <- ~w(32000000000 32999999999 32123456789) do
        assert EuVatNumber.valid?(:LV, n), "expected #{n} to be valid"
      end
    end

    test "rejects legal-entity numbers with bad checksum" do
      # Each fixture bumps the check digit of a known-valid number.
      for n <- ~w(40000000010 50000000003 40123456780) do
        refute EuVatNumber.valid?(:LV, n), "expected #{n} to be invalid"
      end
    end

    test "rejects natural-person numbers with bad checksum" do
      for n <- ~w(01010112340 31129912340 12345678900) do
        refute EuVatNumber.valid?(:LV, n), "expected #{n} to be invalid"
      end
    end

    test "rejects legal-entity numbers whose expected check is 10" do
      # Body 4000000002 → expected = 10 → no single digit can match.
      for n <- ~w(40000000020 40000000029) do
        refute EuVatNumber.valid?(:LV, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:LV, "1234567890")
      refute EuVatNumber.valid?(:LV, "123456789012")
      refute EuVatNumber.valid?(:LV, "1234567890A")
    end
  end

  describe "valid?/2 — :MT" do
    # Fixtures derived from the published weighted-sum algorithm (weights
    # [3, 4, 6, 7, 8, 9]; check pair = 37 - (S mod 37)).
    test "accepts valid numbers" do
      for n <- ~w(58003222 21026403 12345634) do
        assert EuVatNumber.valid?(:MT, n), "expected #{n} to be valid"
      end
    end

    test "accepts the S-mod-37-zero edge case (check pair = 37)" do
      # When S mod 37 == 0, the expected check pair is 37 (d7=3, d8=7).
      for n <- ~w(00000037 99999937) do
        assert EuVatNumber.valid?(:MT, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture tweaks the check pair of a known-valid number.
      for n <- ~w(58003221 21026401 12345600) do
        refute EuVatNumber.valid?(:MT, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:MT, "1234567")
      refute EuVatNumber.valid?(:MT, "123456789")
      refute EuVatNumber.valid?(:MT, "1234567A")
    end
  end

  describe "valid?/2 — :RO" do
    # Fixtures: Romanian Wikipedia / ANAF specification plus derivations
    # from the published weighted-sum algorithm (weights
    # [7, 5, 3, 2, 1, 7, 5, 3, 2] on the 9-digit padded body; check =
    # (S * 10) mod 11, with 10 mapped to 0).
    test "accepts valid numbers" do
      for n <- ~w(2816464 11198699 1234565) do
        assert EuVatNumber.valid?(:RO, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture bumps or alters the check digit of a known-valid number.
      for n <- ~w(2816465 11198690 1234560) do
        refute EuVatNumber.valid?(:RO, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:RO, "1")
      refute EuVatNumber.valid?(:RO, "12345678901")
      refute EuVatNumber.valid?(:RO, "1234567A")
    end
  end

  describe "valid?/2 — :LU" do
    # Fixtures: https://github.com/yolk/valvat/blob/master/spec/valvat/checksum/lu_spec.rb
    test "accepts valid numbers" do
      for n <- ~w(13669580 25361352 23124018 17560609) do
        assert EuVatNumber.valid?(:LU, n), "expected #{n} to be valid"
      end
    end

    test "rejects numbers with bad checksum" do
      # Each fixture swaps the last two digits of a known-valid number.
      for n <- ~w(13669508 25361325 23124081 17560690) do
        refute EuVatNumber.valid?(:LU, n), "expected #{n} to be invalid"
      end
    end

    test "rejects wrong shape" do
      refute EuVatNumber.valid?(:LU, "1366958")
      refute EuVatNumber.valid?(:LU, "136695800")
      refute EuVatNumber.valid?(:LU, "1366958A")
    end
  end
end
