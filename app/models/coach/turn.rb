module Coach
  # Everything one coach reply collects while the model works, server side:
  #
  #   results  every read tool's result, under a ref ("r1", "r2", ...) the
  #            model quotes back when it asks for a UI block;
  #   blocks   the UI blocks Coach::Ui built from those results;
  #   lines    the changes the model drafted (Coach::Proposals), which become
  #            one CoachProposal card the person confirms or not.
  #
  # Nothing here touches the ledger. Coach::ReplyJob turns it into rows once
  # the reply is finished.
  class Turn
    MAX_BLOCKS = 4

    attr_reader :household, :user, :results, :blocks, :lines

    def initialize(household, user)
      @household, @user = household, user
      @results, @blocks, @lines = {}, [], []
    end

    def record(tool, data)
      ref = "r#{@results.size + 1}"
      @results[ref] = { tool: tool, data: data }
      ref
    end

    def result(ref) = @results[ref.to_s.strip]

    def add_block(block)
      return "Only #{MAX_BLOCKS} blocks fit in one answer." if @blocks.size >= MAX_BLOCKS
      @blocks << block
      nil
    end

    # Returns an error message, or nil when the line was added (or was already
    # there: a model that repeats a call doesn't double the change).
    def add_line(line)
      payload = line.to_payload
      return nil if @lines.any? { it.to_payload == payload }
      return "One card holds at most #{Coach::Proposals::MAX_LINES} changes." if @lines.size >= Coach::Proposals::MAX_LINES
      @lines << line
      nil
    end
  end
end
