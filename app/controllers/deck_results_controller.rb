class DeckResultsController < ApplicationController
  before_action :set_deck
  before_action :preload_tournament_entries, only: [ :edit, :update ]
  before_action :set_result, only: [ :edit, :update, :destroy ]
  before_action :set_versions, only: [ :edit, :update ]

  def index
    @results = @deck.deck_results.includes(archetype: :primary_card).order(played_at: :desc)
  end

  def edit; end

  def update
    if @result.update(result_params)
      redirect_to deck_deck_results_path(@deck), notice: "Result updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # The participation page deletes a bye from its own results table (a bye cannot be detached)
  # and asks to come back to it; every other delete returns to the deck's results.
  def destroy
    entry = @result.tournament_entry
    @result.destroy
    if params[:return_to] == "entry" && entry
      redirect_to tournament_entry_path(entry.tournament, entry), notice: "Result deleted."
    else
      redirect_to deck_deck_results_path(@deck), notice: "Result deleted."
    end
  end

  private

  def set_deck
    @deck = current_user.decks.find_by!(key: params[:deck_id])
    authorize @deck, :results?
  end

  # The edit form's tournament picker prints TournamentEntry#picker_label, which reads both the
  # event and the profile — two N+1s without this. Reloaded here rather than preloaded in
  # set_deck because #index and #destroy render no picker and would pay for it too; one extra
  # primary-key SELECT is the same price DecksController pays to preload after authorize.
  #
  # deck_results rides along for the round each option offers (DeckResult.next_rounds), read in
  # Ruby over the loaded rows: one statement whatever the number of participations.
  def preload_tournament_entries
    @deck = current_user.decks
      .includes(:deck_results, tournament_entries: [ :tournament, :tournament_profile ]).find(@deck.id)
    @next_rounds = DeckResult.next_rounds(@deck.deck_results)
  end

  def set_result
    @result = @deck.deck_results.find(params[:id])
  end

  # The edit form's version select, and when each was played. Numbered in one query and dated in
  # two, so the form's cost does not grow with the deck's history.
  def set_versions
    @versions = @deck.ordered_versions
    @periods = Decks::VersionPeriods.call(@versions)
  end

  # deck_version_id is overruled by the model when a participation is attached: the result then
  # takes its participation's version, whatever the select posted.
  def result_params
    params.require(:deck_result).permit(:result, :archetype_id, :notes, :played_at, :match_format, :score,
      :tournament_entry_id, :round, :deck_version_id)
  end
end
