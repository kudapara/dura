# A stand-in for RubyLLM.chat in coach tests (no network, no money). The
# script block plays the model: it gets the tools the app handed over, by
# name, calls them the way RubyLLM would (tool.call(**args)), and returns the
# answer text. Streams that text as one chunk, like a provider would.
module FakeCoachLlm
  class Chat
    attr_reader :tools, :instructions, :history

    def initialize(script)
      @script, @tools, @instructions, @history = script, {}, +"", []
    end

    def with_instructions(text, **) = tap { @instructions << text << "\n" }
    def with_temperature(*) = self
    def with_max_output_tokens(*) = self
    def with_schema(*) = self
    def add_message(role:, content:) = tap { @history << [ role, content ] }

    def with_tools(*tools)
      tools.each { @tools[it.name] = it }
      self
    end

    def ask(question, &block)
      text = @script.call(@tools, question).to_s
      block&.call(Struct.new(:content).new(text))
      Struct.new(:content).new(text)
    end
  end

  # Runs the block with RubyLLM.chat replaced and the coach switched on.
  # Returns the chats made, so a test can look at what was sent.
  def with_fake_llm(script = ->(_tools, _q) { "Fine." })
    chats = []
    original = RubyLLM.method(:chat)
    RubyLLM.define_singleton_method(:chat) { |**| Chat.new(script).tap { chats << it } }
    with_coach_configured(true) { yield chats }
    chats
  ensure
    RubyLLM.define_singleton_method(:chat, original)
  end
end
