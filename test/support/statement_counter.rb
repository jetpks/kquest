# frozen_string_literal: true

# Counts every statement a Sequel connection issues while the block runs.
# Sequel forwards each statement to its `loggers` (one line per statement,
# after it executes — `log_duration`), so a counting logger on that array
# is the exact statement count, no monkey-patching. The N+1 law is pinned
# with this: a pass's statement count must not grow with the corpus.
module StatementCounter
  module_function

  # → [block result, statements (array of SQL strings)]
  def around(conn)
    counter = Counter.new
    conn.loggers << counter
    result = yield
    [result, counter.statements]
  ensure
    conn.loggers.delete(counter) if counter
  end

  class Counter
    attr_reader :statements

    def initialize
      @statements = []
    end

    # Sequel's log_duration prefixes each line with "(0.000123s) "; ROM's
    # relation instrumentation wraps the SQL again with a "(source: …) "
    # frame. Strip both (in that order) so the strings are the SQL itself.
    def info(message) = record(message)
    def warn(message) = record(message)
    def error(message) = record(message)
    def debug(*) = nil
    def close = nil
    def flush = nil

    private

    STATEMENT = /(?=(SELECT|INSERT|UPDATE|DELETE|BEGIN|COMMIT|SAVEPOINT|ROLLBACK|RELEASE)\b)/
    FRAME = /\A(?:\(\d+\.\d+s\) )?(?:\(source: .*?\) )?#{STATEMENT}/
    # Inline timestamp literals (Sequel renders Time args as quoted SQL).
    INSTANT = /'\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(?:\.\d+)?[+-]\d{2}:?\d{2}'/

    def record(message)
      @statements << message.to_s.gsub(FRAME, "").gsub(INSTANT, "'<?instant>'")
    end
  end
end
