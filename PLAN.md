Project: AI Voice — Intelligent Voice Typing & Productivity Platform
 
Act as a principal Flutter engineer, AI architect, mobile product designer and technical product manager.
 
Build a production-ready, cross-platform mobile application using Flutter that transforms natural speech into accurate, intelligent, context-aware written content and actionable workflows.
 
The product should combine the best capabilities of:
 
Wispr Flow: Universal voice typing, personalized vocabulary, snippets and app-specific writing styles.
Superwhisper: Custom modes, configurable AI instructions and multiple transcription models.
Aqua Voice: Context-aware dictation, voice editing and screen-aware intelligence.
Typeless: Natural speech cleanup, filler-word removal, self-correction handling and intelligent formatting.
Willow Voice: Personal writing style, voice-to-message generation and personalization.
Voicy: Cross-platform support, offline transcription and accessibility.
Handy: Local-first transcription, open-source-friendly architecture and privacy.
 
Do not simply clone these products. Build a cohesive product with a superior mobile-first user experience.
 
1. PRODUCT VISION
 
The application should become a personal AI voice interface that allows users to:
 
Speak naturally instead of typing.
Convert unstructured speech into polished writing.
Generate emails, messages, notes and documents.
Rewrite existing text using voice commands.
Remember personal vocabulary, preferences and writing style.
Understand context when explicitly provided or permissioned.
Execute useful actions through connected applications.
Work offline wherever technically possible.
Switch seamlessly between multiple languages.
Maintain privacy and control over personal voice data.
 
Core philosophy:
 
"Speak naturally. Think freely. Get things done."
 
2. TECHNOLOGY STACK
 
Frontend:
 
Flutter (latest stable version).
Dart with sound null safety.
Material 3 design system.
Riverpod for state management.
GoRouter for navigation.
Clean Architecture with feature-first modular organization.
 
Backend:
 
Python FastAPI.
PostgreSQL.
Redis for caching and job management.
Object storage for optional audio storage.
WebSocket for real-time transcription streaming.
 
AI and speech:
 
Pluggable speech-to-text provider architecture.
OpenAI-compatible LLM integration.
Whisper-compatible transcription support.
On-device transcription through supported local models.
Configurable AI model selection.
Text-to-speech for optional voice feedback.
 
Mobile integrations:
 
Android native Kotlin integrations where required.
iOS native Swift integrations where required.
Platform channels for native capabilities.
Secure storage using platform keychains/keystores.
 
Important architectural requirements:
 
Never hardcode API keys in Flutter.
Keep AI providers replaceable.
Use interfaces and dependency injection.
Implement offline-first local persistence.
Build for Android and iOS.
Account for iOS restrictions on background recording and cross-app overlays.
Implement appropriate Android permissions and foreground services.
Never silently capture screen contents or audio.
3. APPLICATION DESIGN
 
Create a modern, premium, minimal interface.
 
Visual direction:
 
Clean and sophisticated.
Dark and light themes.
Smooth micro-interactions.
Large voice recording control.
Minimal navigation.
Accessible typography.
Responsive mobile layouts.
 
Primary navigation:
 
Home
History
Modes
AI Memory
Settings
 
Home screen:
 
Large animated microphone button.
Real-time transcription preview.
Current language selector.
Current AI mode selector.
Recording duration.
Pause/resume controls.
Copy text action.
Generate polished text action.
Recent transcription history.
Quick access to snippets.
Offline/online status.
 
Recording interaction:
 
User taps microphone.
Show recording animation.
Display live transcription where supported.
Detect pauses and natural sentence boundaries.
Allow user to pause, resume or cancel.
Process speech through the selected transcription pipeline.
Apply optional AI cleanup.
Display editable final text.
Allow copying, sharing or saving.
4. DEVELOPMENT PHASES
 
Implement the application in sequential phases.
 
Do not build all features simultaneously.
 
Each phase must have:
 
Functional implementation.
UI implementation.
Data model.
API integration where needed.
Unit tests.
Integration tests.
Error handling.
Documentation.
 
Do not move to the next phase until the current phase passes its acceptance criteria.
 
PHASE 1 — Foundation and basic voice typing
 
Goal: Build a functional voice-to-text application.
 
Features:
 
User onboarding.
Email/social authentication architecture.
Guest mode.
Microphone permission management.
Audio recording.
Speech-to-text integration.
Live transcription preview where supported.
Start, stop, pause and resume recording.
Copy transcription.
Edit transcription manually.
Save transcription locally.
Basic history screen.
Light and dark themes.
Error handling for microphone and network failures.
 
Requirements:
 
Build reusable recording components.
Implement a provider-independent transcription interface.
Persist transcripts locally.
Provide clear recording status.
Prevent accidental recording.
Handle interrupted audio sessions.
 
Acceptance criteria:
 
User can record speech and obtain text.
User can edit and copy the result.
User can access previous transcripts.
App works reliably through common recording interruptions.
PHASE 2 — Intelligent transcription and AI cleanup
 
Goal: Transform raw speech into polished text.
 
Features:
 
Automatic filler-word removal.
Remove unnecessary repetitions.
Handle incomplete sentences.
Understand speech corrections.
 
Example: "I need to meet John on Monday, actually Tuesday."
 
Expected output: "I need to meet John on Tuesday."
 
Intelligent punctuation.
Automatic capitalization.
Paragraph formatting.
Convert spoken lists into bullet points.
Convert spoken numbers into appropriate numerical formats.
Preserve the original meaning.
Multiple output styles:
Raw transcription.
Clean transcription.
Professional.
Casual.
Concise.
Detailed.
Before/after comparison.
Undo AI modifications.
Configurable cleanup intensity.
 
Acceptance criteria:
 
AI should not invent information.
Users can compare raw and polished output.
Users can revert every AI transformation.
PHASE 3 — Personalization and writing intelligence
 
Goal: Make the application understand how each user communicates.
 
Features:
 
Personal vocabulary dictionary.
Custom words and names.
Product and company terminology.
Automatic correction preferences.
Custom replacement rules.
User writing-style profile.
Professional and casual writing profiles.
Learn preferred sentence structure.
Learn punctuation preferences.
Learn frequently used expressions.
Application-specific writing profiles where supported.
Personalization settings.
Import personal vocabulary.
Export personalization data.
Reset learned preferences.
 
Example:
 
User frequently writes: "Please find attached the document."
 
The system should learn this communication preference and use it when generating similar professional messages.
 
Important:
 
Learning must be transparent.
Users must be able to inspect and delete learned information.
Do not silently train on private content.
 
Acceptance criteria:
 
Personalized suggestions improve over time.
Users can control their writing profile.
Personalization can be disabled.
PHASE 4 — AI writing assistant and voice-to-message
 
Goal: Convert spoken intent into finished communication.
 
Features:
 
Speak-to-write.
Speak-to-email.
Speak-to-WhatsApp message.
Speak-to-SMS.
Speak-to-social media post.
Speak-to-document.
Speak-to-meeting summary.
Speak-to-task description.
Speak-to-professional response.
Translate while generating text.
Rewrite selected text.
Expand selected text.
Shorten selected text.
Change tone.
Correct grammar.
Improve clarity.
Generate multiple versions.
Summarize long text.
Generate subject lines.
Generate structured content.
 
Example:
 
User says: "Tell Rahul that the meeting has been moved to tomorrow and ask him to bring the presentation."
 
The AI should generate a natural, polished message rather than transcribe the sentence literally.
 
Include predefined AI actions:
 
Make professional.
Make friendly.
Make concise.
Fix grammar.
Explain simply.
Translate.
Summarize.
Improve clarity.
Continue writing.
 
Acceptance criteria:
 
The system distinguishes dictation from intent-based writing.
Output is editable before sharing.
The user controls whether meaning can be rephrased.
PHASE 5 — Custom voice modes and workflow engine
 
Goal: Give users complete control over how speech is interpreted.
 
Create a custom mode system.
 
Default modes:
 
General Dictation.
Professional Email.
Casual Chat.
Coding.
Meeting Notes.
Brainstorming.
Academic Writing.
Social Media.
Translation.
Personal Assistant.
 
Each mode should support:
 
Name.
Description.
Icon.
Language.
Transcription provider.
AI model.
System instructions.
Cleanup preferences.
Output format.
Vocabulary rules.
Custom shortcuts.
 
Allow users to create their own modes.
 
Example custom mode:
 
Name: Developer Mode
 
Instructions:
 
Preserve programming terminology.
Recognize technical abbreviations.
Format code-related content clearly.
Do not rewrite code identifiers.
Produce concise engineering notes.
 
Advanced features:
 
Import/export modes.
Duplicate modes.
Share modes.
Mode templates.
Per-mode model selection.
Per-mode transcription settings.
 
Acceptance criteria:
 
Users can create and edit modes without coding.
Each mode produces consistently different outputs.
Mode configurations are persisted and synchronized.
PHASE 6 — Voice snippets and command shortcuts
 
Goal: Reduce repetitive communication.
 
Features:
 
Custom voice shortcuts.
Text expansion.
Frequently used phrases.
Personal templates.
Dynamic placeholders.
Context-aware templates.
Shortcut categories.
Import/export snippets.
Search snippets.
Shared team snippets.
 
Example:
 
Shortcut: "My email signature"
 
Output: "Best regards, [User Name] [Company Name]"
 
Advanced examples:
 
"Create follow-up email" "Insert meeting agenda" "Insert project update"
 
Allow the user to speak a shortcut name and retrieve its associated content.
 
Important:
 
Require confirmation for ambiguous shortcuts.
Never execute destructive actions automatically.
PHASE 7 — Multilingual and advanced speech recognition
 
Goal: Make voice typing accessible to multilingual users.
 
Features:
 
Automatic language detection.
Manual language selection.
Multilingual transcription.
Code-switching detection.
Translation.
Accent robustness.
Custom pronunciation dictionary.
Domain-specific vocabulary.
Regional language preferences.
Language-specific punctuation and formatting.
 
Prioritize:
 
English.
Hindi.
Hinglish.
Spanish.
French.
German.
Portuguese.
Arabic.
Japanese.
 
Example:
 
Input: "Kal client ke saath meeting schedule karni hai, please send an invite."
 
Expected output: "Schedule a meeting with the client tomorrow and send an invite."
 
Allow the user to select:
 
Preserve original language.
Convert to English.
Convert to Hindi.
Generate bilingual output.
 
Acceptance criteria:
 
Language detection is configurable.
Code-switching is preserved when requested.
Translation is separate from transcription.
PHASE 8 — Context-aware AI assistant
 
Goal: Understand what the user is working on.
 
Features:
 
User-provided contextual notes.
Clipboard context with explicit permission.
Selected-text editing.
Context-aware rewriting.
App-specific modes.
Document context.
Project-specific vocabulary.
Personal knowledge base.
Search previous transcripts.
Retrieve relevant previous information.
Context-aware response generation.
 
Example:
 
User selects a paragraph and says: "Make this more concise and professional."
 
The application should modify the selected text while preserving the original meaning.
 
Advanced functionality:
 
Optional screen-context integration where platform policies permit.
Explicit screenshot-based context.
OCR for user-selected images.
Context isolation between workspaces.
Context expiration controls.
 
Privacy:
 
Never collect screen contents in the background.
Obtain explicit permission before accessing external context.
Show users what context is being sent to AI providers.
PHASE 9 — AI Memory and personal knowledge
 
Goal: Build a long-term personal intelligence layer.
 
Features:
 
Personal profile.
Communication preferences.
Frequently used names.
Personal vocabulary.
Projects and topics.
Frequently referenced information.
Searchable memory.
Memory editing.
Memory deletion.
Memory import/export.
Context retrieval.
Workspace separation.
 
Example:
 
User says: "Write an update to the client about Project Apollo."
 
The assistant can retrieve relevant information previously saved about Project Apollo, if the user has enabled that memory and provided the necessary context.
 
Implement:
 
Structured memory.
Embeddings and vector search.
Memory expiration.
User-controlled retention.
Source references.
Explicit memory confirmation.
 
Do not assume every recorded conversation should become permanent memory.
 
PHASE 10 — Voice-to-action and automation
 
Goal: Move beyond transcription into productivity execution.
 
Features:
 
Create tasks using voice.
Create reminders.
Create calendar events.
Draft emails.
Generate messages.
Create notes.
Generate meeting agendas.
Create follow-up tasks.
Integrate with external productivity services.
Workflow templates.
Multi-step task planning.
Confirmation before executing actions.
 
Example:
 
User says: "Remind me to call Rahul tomorrow at 10 AM."
 
Expected workflow:
 
Extract task.
Extract date and time.
Show a confirmation.
Create reminder after approval.
 
Integrations should use secure OAuth and provider APIs.
 
Initial integrations:
 
Google Calendar.
Google Tasks.
Gmail.
Notion.
Slack.
 
Never execute financial, destructive or externally visible actions without appropriate user confirmation.
 
PHASE 11 — Offline and privacy-first architecture
 
Goal: Keep essential functionality available without internet.
 
Features:
 
Local transcription model support.
Offline recording.
Offline transcription queue.
Local transcript storage.
Offline dictionary.
Local custom modes.
Optional on-device AI cleanup.
Background synchronization.
Conflict resolution.
Manual deletion and data export.
 
Privacy controls:
 
Cloud transcription toggle.
Local-only mode.
Audio retention controls.
Transcript retention controls.
Delete all user data.
Provider-specific privacy settings.
Secure token storage.
Encryption at rest and in transit.
 
Clearly identify which features require internet connectivity.
 
PHASE 12 — Advanced productivity and premium capabilities
 
Goal: Build a complete AI voice productivity ecosystem.
 
Features:
 
Voice command center.
Multi-step workflows.
Advanced AI model routing.
Model selection by task.
Transcription quality settings.
Meeting transcription.
Speaker identification where supported.
Meeting summaries.
Action-item extraction.
Personal productivity analytics.
Voice usage statistics.
Time saved estimates.
Custom automation marketplace.
Community-shared modes.
Team vocabulary and templates.
Team collaboration.
Subscription management.
Usage limits and billing.
Advanced search.
Cross-device synchronization.
5. MOBILE-SPECIFIC REQUIREMENTS
 
Because this is a Flutter mobile application, prioritize mobile-native capabilities.
 
Android:
 
Foreground microphone service where permitted.
Notification controls for active recordings.
Quick Settings tile where supported.
Home screen widget.
Share sheet integration.
Clipboard integration.
Keyboard integration where feasible.
Accessibility-aware interactions.
Floating controls only where permitted and user-enabled.
 
iOS:
 
Microphone recording with appropriate permissions.
Share sheet integration.
Keyboard extension exploration.
App Intents and Shortcuts integration where available.
Lock-screen controls where supported.
Background audio session handling within Apple's policies.
Widgets and supported system integrations.
 
Important platform constraint:
 
Do not assume an ordinary Flutter app can inject text into every other application. Implement supported alternatives such as share sheets, keyboard extensions, copy/paste and platform-approved integrations.
 
6. DATABASE DESIGN
 
Create database models for:
 
Users
UserSettings
Transcriptions
AudioSessions
CustomModes
ModeInstructions
PersonalDictionary
VocabularyRules
WritingProfiles
Snippets
AIConversations
AIRequests
PersonalMemories
Projects
Workspaces
Integrations
WorkflowTemplates
WorkflowExecutions
UsageStatistics
SubscriptionPlans
 
Requirements:
 
UUID primary keys.
Created and updated timestamps.
User ownership.
Appropriate indexing.
Data isolation.
Soft deletion where appropriate.
Database migrations.
7. ARCHITECTURE AND CODE ORGANIZATION
 
Use feature-first Clean Architecture.
 
Suggested Flutter structure:
 
lib/ app/ app.dart router.dart theme/ core/ constants/ errors/ network/ storage/ permissions/ audio/ utilities/ services/ features/ onboarding/ authentication/ home/ recording/ transcription/ history/ ai_cleanup/ writing_assistant/ modes/ snippets/ dictionary/ personalization/ languages/ context/ memory/ workflows/ integrations/ offline/ settings/ subscription/ shared/ widgets/ models/
 
Backend:
 
backend/ app/ api/ core/ models/ schemas/ services/ repositories/ ai/ transcription/ llm/ cleanup/ personalization/ memory/ integrations/ workflows/ database/ tests/
 
Use repository patterns, dependency injection and clear interfaces.
 
8. DESIGN SYSTEM AND COMPONENTS
 
Create reusable components:
 
VoiceRecordingButton
RecordingWaveform
LiveTranscriptionCard
TranscriptionEditor
AIRewritePanel
ModeSelector
LanguageSelector
SnippetCard
VocabularyEditor
WritingStyleSelector
MemoryCard
WorkflowCard
HistoryList
AudioPlayer
OfflineStatusIndicator
ModelSelector
ConfirmationDialog
 
Design the UI with consistent:
 
Spacing.
Typography.
Colors.
Border radii.
Icons.
Animation.
Accessibility.
Loading states.
Empty states.
Error states.
9. SECURITY AND RELIABILITY
 
Implement:
 
Secure authentication.
Role-based authorization where needed.
OAuth for integrations.
Secure token management.
Rate limiting.
API request validation.
User-level data isolation.
Audio access restrictions.
Encryption in transit and at rest.
Permission transparency.
Consent management.
Data deletion workflows.
Audit logging for sensitive actions.
 
Never:
 
Record without user awareness.
Expose API credentials in client code.
Store unnecessary raw audio indefinitely.
Send private context without permission.
Execute sensitive external actions without confirmation.
10. TESTING AND QUALITY ASSURANCE
 
For every phase, create:
 
Unit tests.
Widget tests.
Integration tests.
API tests.
Permission tests.
Offline tests.
Audio interruption tests.
Error handling tests.
Security tests.
Performance tests.
 
Test scenarios:
 
Microphone permission denied.
Network disconnected.
Recording interrupted by phone call.
Application backgrounded.
Long recordings.
Incorrect transcription.
Mixed-language speech.
AI provider unavailable.
Offline synchronization.
Duplicate workflow execution.
Invalid integration credentials.
11. DEVELOPMENT EXECUTION RULES
 
Follow these instructions strictly:
 
Start with architecture and project setup.
Build a complete Phase 1 before beginning Phase 2.
Do not create fake working functionality.
Use real API integrations where credentials are configured.
Use mock providers only for development and testing.
Keep every feature modular.
Write production-quality, maintainable code.
Provide loading, error and empty states.
Document environment variables.
Maintain a README.
Provide database migrations.
Keep Android and iOS implementations separately documented.
Never silently skip a feature.
Clearly identify platform limitations.
Maintain a feature implementation checklist.
 
At the end of every phase, provide:
 
Features completed.
Files created or modified.
Architecture decisions.
APIs implemented.
Database changes.
Tests executed and results.
Known limitations.
Instructions to run the application.
Remaining tasks for the next phase.
12. FINAL DELIVERABLE
 
The final application must include:
 
Complete Flutter mobile application.
Android and iOS support.
Fast and reliable speech-to-text.
AI-powered text cleanup.
Personal writing intelligence.
Custom voice modes.
Voice shortcuts and snippets.
Multilingual dictation.
Context-aware editing.
AI memory.
Voice-to-action workflows.
Offline capabilities.
Privacy controls.
Secure backend.
Subscription architecture.
Production documentation.
Automated tests.
 
The product should feel like a combination of a personal AI writer, intelligent voice keyboard and productivity assistant.
 
Start by presenting the architecture, implementation plan and Phase 1 project structure. Then implement Phase 1 completely. Do not attempt to implement every phase in a single response.
