module Tournaments
  # One member's participation in one event. Every entry lookup goes through
  # current_user.tournament_entries, so a stranger's entry is a RecordNotFound rather than a
  # policy question; the *event* named in the URL is looked up unscoped, because it is public.
  class EntriesController < ApplicationController
    before_action :set_tournament
    before_action :set_entry, only: %i[show edit update destroy attach_results detach_result]
    before_action :set_form_collections, only: %i[new create edit update]
    before_action :set_periods, only: %i[edit update]

    def show
      authorize @entry
      @unassigned_results = @entry.deck.deck_results
        .where(tournament_entry_id: nil).order(played_at: :desc)
      # Over the results set_entry preloads, so it costs no query; nil when there is nothing to
      # project (#274). The win rate is the page's own GET parameter and is never stored.
      @projection = Tournaments::EntryProjection.call(
        entry: @entry, tournament: @tournament, today: Date.current, win_rate: params[:win_rate]
      )
    end

    def new
      @entry = current_user.tournament_entries.build(tournament: @tournament)
      authorize @entry, :create?
    end

    def create
      @entry = current_user.tournament_entries.build(entry_params.merge(tournament: @tournament))
      authorize @entry, :create?

      if save_with_version(resolve: true)
        redirect_to tournament_entry_path(@tournament, @entry), notice: "Participation recorded."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      authorize @entry
    end

    def update
      authorize @entry
      @entry.assign_attributes(entry_params)

      # A new deck needs a version of its own; the one the select posted belongs to the old deck.
      if save_with_version(resolve: @entry.deck_id_changed?)
        redirect_to tournament_entry_path(@tournament, @entry), notice: "Participation updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      authorize @entry
      @entry.destroy
      redirect_to mine_tournaments_path, notice: "Participation deleted."
    end

    def attach_results
      authorize @entry, :attach_results?
      Tournaments::ResultAttacher.call(entry: @entry, result_ids: params[:deck_result_ids])

      redirect_to tournament_entry_path(@tournament, @entry), notice: "Results attached."
    rescue Tournaments::ResultAttacher::RoundsExhausted
      redirect_to tournament_entry_path(@tournament, @entry),
        alert: "A participation holds at most #{DeckResult::MAX_ROUND} rounds: nothing was attached."
    end

    def detach_result
      authorize @entry, :detach_result?
      result = @entry.deck_results.find(params[:deck_result_id])
      # A bye has no meaning outside its participation, and the model refuses one there; the page
      # offers Delete on a bye's row instead. Checked here so the refusal is a sentence, not a 500.
      if result.bye?
        return redirect_to tournament_entry_path(@tournament, @entry),
          alert: "A bye only exists within its participation: delete it instead."
      end

      # The model clears the round with the participation.
      result.update!(tournament_entry_id: nil)
      redirect_to tournament_entry_path(@tournament, @entry), notice: "Result detached."
    end

    private

    def set_tournament
      @tournament = Tournament.with_standard_pool.find(params[:tournament_id])
    end

    def set_entry
      # Scoped by @tournament too, not just current_user: the entry is the reader's own either
      # way, but Tournaments::Entries::Form prints the URL's tournament name and date in its
      # read-only header precisely so the user knows which event they are filling in — a
      # mismatched pair must 404 rather than render somebody else's event above this entry.
      @entry = current_user.tournament_entries
        .includes(:deck, :tournament_profile, deck_results: :archetype)
        .find_by!(id: params[:id], tournament_id: @tournament.id)
      # The very row the lookup was scoped by. TournamentEntry#division_field reads the event's
      # division columns, and without this the entry would re-read the event a second time.
      @entry.tournament = @tournament
    end

    def set_form_collections
      @decks = current_user.decks.order(:name)
      @tournament_profiles = current_user.tournament_profiles.order(:player_name)
      # The edit form's version select. Read before #update assigns anything, so it lists the
      # versions of the deck the entry was saved with.
      @entry_versions = @entry&.persisted? ? @entry.deck.ordered_versions : []
    end

    # What the edit form's version select prints beside each version: when it was played.
    def set_periods
      @periods = Decks::VersionPeriods.call(@entry_versions)
    end

    def entry_params
      params.require(:tournament_entry).permit(
        :deck_id, :deck_version_id, :tournament_profile_id, :participant_count, :placement, :championship_points
      )
    end

    # Resolves the version and saves in one transaction, with save!, so a version snapshotted
    # for an entry that then fails validation does not survive it. A deck that is not the
    # member's is never resolved: the entry refuses it anyway, and resolving first would snapshot
    # a stranger's deck. On ChoiceRequired nothing has been written and the form asks.
    def save_with_version(resolve:)
      skipped = false
      TournamentEntry.transaction do
        if resolve
          deck = current_user.decks.find_by(id: @entry.deck_id)
          skipped = deck.nil?
          @entry.deck_version = Decks::VersionResolver.call(deck: deck, choice: params[:version_choice]) if deck
        end
        @entry.save!
      end
      true
    rescue ActiveRecord::RecordInvalid
      # A skipped resolution leaves the version missing, or the old deck's: the deck's own error
      # already says why, and a version error would name a field the new form does not have.
      @entry.errors.delete(:deck_version) if skipped
      false
    rescue Decks::VersionResolver::ChoiceRequired => e
      @version_prompt = { current: e.current_number, next: e.next_number, message: e.message }
      # Validate anyway, so the form shows any other error beside the question rather than
      # after it — valid? also fills errors[:deck_version], which the question answers.
      @entry.valid?
      @entry.errors.delete(:deck_version)
      false
    end
  end
end
