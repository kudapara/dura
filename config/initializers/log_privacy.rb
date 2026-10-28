# Keeps household data out of the logs even when RAILS_LOG_LEVEL=debug
# (security F-1). Request params, SQL binds and #inspect are covered by
# filter_parameter_logging.rb. Two libraries log payloads at debug that no
# filter can reach:
#
# - Action Cable logs every broadcast and channel transmission, i.e. the
#   rendered envelope cards, activity rows (entry notes) and coach replies.
# - RubyLLM logs request and response bodies (coach chats, receipt reads)
#   whenever its logger answers debug? with true.
#
# Both get the app logger behind this wrapper, which drops debug and reports
# debug? as false. Info and above still go to the normal log.
class InfoFloorLogger < SimpleDelegator
  def debug(*) = true
  def debug? = false
  def level = [ __getobj__.level, Logger::INFO ].max

  def add(severity, *args, &block)
    return true if (severity || Logger::UNKNOWN) < Logger::INFO
    __getobj__.add(severity, *args, &block)
  end
  alias_method :log, :add
end

# Runs after Action Cable's own `logger ||= Rails.logger` hook.
ActiveSupport.on_load(:action_cable) { self.logger = InfoFloorLogger.new(::Rails.logger) }
