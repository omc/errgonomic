# frozen_string_literal: true

require_relative '../option'
require_relative '../result'

# Collections of Options and Results: the all-or-nothing collection, which
# Rust spells as a collect into Option<Vec<T>> or Result<Vec<T>, E>, and the
# drop-the-absent collection, which Rust spells as iter.flatten(). On
# Enumerable rather than Array so they compose with map, and so anything that
# yields wrappers can be collected.
module Enumerable
  # Collect an Enumerable of Options into an Option of an Array, stopping at
  # the first None. A member that is not an Option raises unconditionally:
  # with_ambiguous_downstream_errors relaxes what a block returned, not what
  # a caller passed in.
  #
  # @return [Errgonomic::Option::Any]
  #
  # @example
  #   [Some(1), Some(2)].sequence_options # => Some([1, 2])
  #
  # @example
  #   [Some(1), None(), Some(3)].sequence_options # => None()
  #
  # @example
  #   [].sequence_options # => Some([])
  #
  # @example a lazy enumerable is read only as far as the first None
  #   seen = []
  #   lazy = [Some(1), None(), Some(3)].lazy.map { |o| seen << o; o }
  #   lazy.sequence_options # => None()
  #   seen.size # => 2
  #
  # @example
  #   [Some(1), 2].sequence_options # => raise Errgonomic::TypeMismatchError, "cannot sequence_options Integer; it is not an Option"
  #
  # @example a Hash yields pairs, which are Arrays
  #   { a: Some(1) }.sequence_options # => raise Errgonomic::TypeMismatchError, "cannot sequence_options Array; it is not an Option"
  #
  # @example sequence a Hash by its values
  #   { a: Some(1), b: Some(2) }.values.sequence_options # => Some([1, 2])
  def sequence_options
    values = []
    each do |member|
      unless member.is_a?(Errgonomic::Option::Any)
        raise Errgonomic::TypeMismatchError,
              "cannot sequence_options #{member.class}; it is not an Option"
      end
      return None() if member.none?

      member.tap_some { |value| values << value }
    end
    Some(values)
  end

  # Drop the None members of an Enumerable of Options and unwrap the Somes,
  # which Rust spells as iter.flatten(). The answer is always an Array, so a
  # lazy enumerable is read to its end. Only the members' own layer comes
  # off: an Option nested inside a Some is a value like any other. A member
  # that is not an Option raises unconditionally, on the same terms as
  # sequence_options.
  #
  # @return [Array]
  #
  # @example
  #   [Some(1), None(), Some(3)].flatten_options # => [1, 3]
  #
  # @example
  #   [].flatten_options # => []
  #
  # @example
  #   [None(), None()].flatten_options # => []
  #
  # @example one level only
  #   [Some(Some(1))].flatten_options # => [Some(1)]
  #
  # @example
  #   [Some(1), 2].flatten_options # => raise Errgonomic::TypeMismatchError, "cannot flatten_options Integer; it is not an Option"
  #
  # @example a Hash yields pairs, which are Arrays
  #   { a: Some(1) }.flatten_options # => raise Errgonomic::TypeMismatchError, "cannot flatten_options Array; it is not an Option"
  #
  # @example flatten a Hash by its values
  #   { a: Some(1), b: None() }.values.flatten_options # => [1]
  #
  # @example a lazy enumerable is read to the end and answers an Array
  #   seen = []
  #   lazy = [Some(1), None(), Some(3)].lazy.map { |o| seen << o; o }
  #   lazy.flatten_options # => [1, 3]
  #   seen.size # => 3
  def flatten_options
    each_with_object([]) do |member, values|
      unless member.is_a?(Errgonomic::Option::Any)
        raise Errgonomic::TypeMismatchError,
              "cannot flatten_options #{member.class}; it is not an Option"
      end

      member.tap_some { |value| values << value }
    end
  end

  # Map each member through a block that answers an Option, dropping the
  # Nones and unwrapping the Somes, which Rust spells as filter_map. The
  # answer is always an Array. Ruby's own filter_map cannot stand in for it:
  # it drops what is falsy, and a None is an object, so it is kept.
  #
  # What the block answers is checked the way and_then checks its block: a
  # result that is not an Option raises, unless the caller has asked for
  # with_ambiguous_downstream_errors, which relaxes what a block returned.
  # Under it such a result is kept as it stands, as and_then hands it back.
  #
  # Without a block it answers an Enumerator, as Ruby's filter_map does, so
  # with_index and its kin chain onto it.
  #
  # @return [Array, Enumerator]
  #
  # @example
  #   [1, 2, 3, 4].filter_map_options { |n| n.even? ? Some(n * 2) : None() } # => [4, 8]
  #
  # @example a reader that answers an Option, by name
  #   book = Struct.new(:isbn)
  #   books = [book.new(Some('978-0')), book.new(None()), book.new(Some('978-1'))]
  #   books.filter_map_options(&:isbn) # => ['978-0', '978-1']
  #
  # @example
  #   [].filter_map_options { |n| Some(n) } # => []
  #
  # @example Ruby's filter_map keeps a None, because a None is truthy
  #   [1, 2].filter_map { |n| n.even? ? Some(n * 2) : None() } # => [None(), Some(4)]
  #   [1, 2].filter_map_options { |n| n.even? ? Some(n * 2) : None() } # => [4]
  #
  # @example
  #   [1, 2].filter_map_options { |n| n * 2 } # => raise Errgonomic::TypeMismatchError, "cannot filter_map_options Integer; it is not an Option"
  #
  # @example the opt-out keeps what the block returned
  #   Errgonomic.with_ambiguous_downstream_errors do
  #     [1, 2].filter_map_options { |n| n.even? ? Some(n) : n }
  #   end # => [1, 2]
  #
  # @example without a block
  #   %w[a b c].filter_map_options.with_index { |s, i| i.odd? ? None() : Some(s * 2) } # => ['aa', 'cc']
  def filter_map_options
    return to_enum(:filter_map_options) unless block_given?

    each_with_object([]) do |member, values|
      option = yield(member)
      next option.tap_some { |value| values << value } if option.is_a?(Errgonomic::Option::Any)
      next values << option if Errgonomic.give_me_ambiguous_downstream_errors?

      raise Errgonomic::TypeMismatchError, "cannot filter_map_options #{option.class}; it is not an Option"
    end
  end

  # Collect an Enumerable of Results into a Result of an Array, stopping at
  # the first Err, which is returned as it stands so it keeps its error.
  # A member that is not a Result raises on the same terms as
  # sequence_options.
  #
  # @return [Errgonomic::Result::Any]
  #
  # @example
  #   [Ok(1), Ok(2)].sequence_results # => Ok([1, 2])
  #
  # @example
  #   [Ok(1), Err(:nope), Ok(3)].sequence_results # => Err(:nope)
  #
  # @example
  #   [].sequence_results # => Ok([])
  #
  # @example a lazy enumerable is read only as far as the first Err
  #   seen = []
  #   lazy = [Ok(1), Err(:nope), Ok(3)].lazy.map { |r| seen << r; r }
  #   lazy.sequence_results # => Err(:nope)
  #   seen.size # => 2
  #
  # @example
  #   [Ok(1), Some(2)].sequence_results # => raise Errgonomic::TypeMismatchError, "cannot sequence_results Errgonomic::Option::Some; it is not a Result"
  #
  # @example sequence a Hash by its values
  #   { a: Ok(1), b: Ok(2) }.values.sequence_results # => Ok([1, 2])
  def sequence_results
    values = []
    each do |member|
      unless member.is_a?(Errgonomic::Result::Any)
        raise Errgonomic::TypeMismatchError,
              "cannot sequence_results #{member.class}; it is not a Result"
      end
      return member if member.err?

      member.tap_ok { |value| values << value }
    end
    Ok(values)
  end
end
