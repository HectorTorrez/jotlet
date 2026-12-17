import SwiftUI

enum AIApplyMode: String, Sendable {
    case newNote
    case replace
    case insertTop
    case insertBottom
}

enum AIPreset: String, CaseIterable, Identifiable, Sendable {
    case organizeMeeting
    case tidyUp
    case extractTasks
    case summarize
    case followUp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .organizeMeeting: String(localized: "Organize Meeting Transcript")
        case .tidyUp: String(localized: "Tidy Up Note")
        case .extractTasks: String(localized: "Extract Action Items")
        case .summarize: String(localized: "Summarize (TL;DR)")
        case .followUp: String(localized: "Draft Follow-Up Message")
        }
    }

    var subtitle: String {
        switch self {
        case .organizeMeeting: String(localized: "Summary, decisions, checklist tasks & topics")
        case .tidyUp: String(localized: "Clean headings, bullets & checklists")
        case .extractTasks: String(localized: "Pull out every to-do as a checklist")
        case .summarize: String(localized: "Short overview of key points")
        case .followUp: String(localized: "Ready-to-send recap for Slack or email")
        }
    }

    var systemImage: String {
        switch self {
        case .organizeMeeting: "person.2.wave.2.fill"
        case .tidyUp: "wand.and.stars"
        case .extractTasks: "checklist"
        case .summarize: "text.alignleft"
        case .followUp: "paperplane.fill"
        }
    }

    var tint: Color {
        switch self {
        case .organizeMeeting: .purple
        case .tidyUp: .blue
        case .extractTasks: .green
        case .summarize: .orange
        case .followUp: .teal
        }
    }

    var defaultApplyMode: AIApplyMode {
        switch self {
        case .organizeMeeting, .followUp: .newNote
        case .tidyUp: .replace
        case .summarize: .insertTop
        case .extractTasks: .insertBottom
        }
    }

    var instruction: String {
        switch self {
        case .organizeMeeting:
            """
            Organize this meeting transcript into clean, structured meeting notes.
            Use the following sections (omit any section that has no relevant content):
            # <Short descriptive meeting title>
            ## Summary
            3 to 5 concise sentences capturing the purpose and outcome.
            ## Decisions
            - Clear bullet points for every decision made.
            ## Action Items
            - [ ] Task description — Owner (if mentioned), Due date (if mentioned)
            ## Key Topics
            - Grouped bullet points of main discussions and context.
            ## Open Questions & Blockers
            - Unresolved questions or risks raised during the meeting.
            """
        case .tidyUp:
            """
            Clean up and organize this note into clear, well-structured Markdown.
            Use headings, bullet lists, and `- [ ]` checklists where appropriate.
            Preserve all facts, names, links, and meaning without inventing new details.
            """
        case .extractTasks:
            """
            Extract every action item, commitment, and to-do from this note as a Markdown checklist (`- [ ] ...`).
            Include the owner and due date when mentioned. If there are no tasks, say so briefly.
            """
        case .summarize:
            """
            Write a concise TL;DR summary of this note: a short 2–3 sentence overview followed by 3–5 bullet points of the most important takeaways.
            """
        case .followUp:
            """
            Draft a concise, friendly follow-up message based on this note that is ready to paste into Slack or email.
            Include a brief thank-you/recap, key decisions, and next steps with owners if mentioned.
            """
        }
    }
}
