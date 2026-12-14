# frozen_string_literal: true

require "kernel/sync"

module Kquest
  module Queries
    # One completion through the quest's LIVE OPERATOR SESSION (the one-writer
    # law applies — a live orchestrator session blocks it), so spend and usage
    # are recorded like any other exchange. Shared by the one-off proposers
    # (chapter adjacency, claim linking). `complete.(instructions:, prompt:)`
    # → the assistant's text blocks joined; thinking dropped.
    module OperatorCompletion
      THINKING = Integer(ENV.fetch("KQUEST_PROPOSER_MAX_TOKENS", "32_000").delete("_"), 10)

      def self.for(conn:, quest:, user:, session:, provider:, thinking: :low, max_tokens: THINKING)
        lambda do |instructions:, prompt:|
          Sync do
            desk = Kquest::Engine::ProviderDesk.new(
              conn: conn, provider_row: provider,
              session: {id: session[:id], user_id: user[:id], quest_id: quest[:id],
                        phase_id: session[:phase_id], model: provider[:model_id]}
            )
            begin
              chat = Fast::Completions::Chat.new(client: desk.client, model: desk.model)
              chat.with_instructions(instructions).with_max_output_tokens(max_tokens)
              chat.with_thinking_level(thinking) if thinking
              chat.add_message(Fast::Completions::Message.user(prompt))
              final = chat.step { |_ev| }
              Array(final.content).filter_map { |b| b[:text] if b[:type] == :text }.join
            ensure
              desk.close
            end
          end
        end
      end

      # The quest's operator session, opened (find-or-launch) for a one-off.
      def self.open_session!(conn:, quest:)
        user_row = conn[:users].where(id: quest[:user_id]).first or raise "no owner"
        user = {id: user_row[:id], username: user_row[:username]}
        session = Kquest::Ui::OperatorWrite.open_session!(conn, user: user, quest: quest,
                                                           purpose: "operator_write")
        [user, session]
      end
    end
  end
end
