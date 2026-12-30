;;; $DOOMDIR/+speedbar.el --- Speedbar sidebar -*- lexical-binding: t; -*-

;; Based on work by Benjamin Leis.

;;; Commentary:
;; Makes the built-in speedbar look and behave like Treemacs and Dirvish: a
;; "project view" without ignored files (`p', and automatic when opened from a
;; project file), nerd-icons glyphs, git state, line highlight, breadcrumbs,
;; tooltips and file following.

;;; Code:

;;; Info, tooltips and copying

(defun my/speedbar--file-type (file)
  "Describe FILE's type: \"directory\", else its mode or extension."
  (if (file-directory-p file)
      "directory"
    (let* ((mode (assoc-default file auto-mode-alist #'string-match))
           (mode (if (consp mode) (car mode) mode))
           (ext (file-name-extension file)))
      (cond ((and mode (symbolp mode) (not (eq mode 'ignore)))
             (upcase-initials
              (string-replace
               "-" " " (replace-regexp-in-string
                        "\\(?:-ts\\)?-mode\\'" "" (symbol-name mode)))))
            (ext (format ".%s file" ext))
            ("unknown")))))

(defun my/speedbar-help-echo ()
  "Return the item info, plus file type, for the speedbar row at point."
  (let ((info (speedbar-item-info))
        (file (speedbar-line-file)))
    (if (and info file)
        (format "%s\nType: %s" info (my/speedbar--file-type file))
      info)))

(defadvice! my/speedbar-item-info-vc-a (fn &optional filename)
  "Add the file's `vc-state' to its info."
  :around #'speedbar-item-info-file-helper
  (when-let* ((info (funcall fn filename)))
    (let* ((file (or filename (speedbar-line-file)))
           (state (and (not (file-remote-p file))
                       (not (file-directory-p file))
                       (ignore-errors (vc-state file)))))
      (if state (dframe-message "%s  [vc: %s]" info state) info))))

(defun my/speedbar-copy-path (&optional name-only)
  "Copy the current line's full path, or with NAME-ONLY just its name."
  (interactive)
  (let* ((path (directory-file-name
                (or (speedbar-line-file)
                    (user-error "No file or directory on this line"))))
         (text (if name-only (file-name-nondirectory path) path)))
    (kill-new text)
    (message "Copied: %s" text)))

(defun my/speedbar-copy-name ()
  "Copy the name of the current line's file or directory."
  (interactive)
  (my/speedbar-copy-path t))

;;; Icons

(defface my/speedbar-dir-icon '((t :inherit dired-directory))
  "Face for speedbar directory glyphs."
  :group 'speedbar)

(defface my/speedbar-file-icon '((t :inherit default :height 1.2))
  "Face for speedbar file glyphs."
  :group 'speedbar)

(defadvice! my/speedbar-glyph-a (fn start length)
  "Show a nerd-icons folder or file in place of its marker."
  :around #'speedbar-insert-image-button-maybe
  (let ((spec (pcase (buffer-substring-no-properties start (+ start length))
                ("<+>" '("nf-md-folder" . my/speedbar-dir-icon))
                ("<->" '("nf-md-folder_open" . my/speedbar-dir-icon))
                ("< >" '("nf-md-folder_outline" . my/speedbar-dir-icon))
                ((or "[ ]" "[?]") '("nf-md-file" . my/speedbar-file-icon))
                ((or "[+]" "[-]") '("nf-md-note_plus" . my/speedbar-file-icon)))))
    (if (and spec (require 'nerd-icons nil t))
        (add-text-properties
         start (+ start length)
         (list 'display (nerd-icons-mdicon (car spec) :face (cdr spec))
               'face nil
               'rear-nonsticky '(display face)))
      (funcall fn start length))))

;;; Project view
;; Only the tracked files (outside version control, the project's files) of the
;; current project.el or Projectile project.  `p' enters it; `f' (or any other
;; view) leaves it.

(defvar my/speedbar-project-view-p nil
  "Non-nil while speedbar shows only the files of a project.")

(defvar my/speedbar--project-root nil
  "Root directory shown by the speedbar project view.")

(defvar my/speedbar--cache (make-hash-table :test #'equal)
  "Cache of ROOT -> (STAMP FILES DIRS) for the project files under ROOT.
Listing a big project takes seconds, so every project keeps its own entry.")

(defvar my/speedbar--listers (make-hash-table :test #'equal)
  "Hash of ROOT -> process listing its files.")

(defun my/speedbar--root-of (dir)
  "Return the project root containing DIR, or nil."
  (when-let* ((pr (and dir (not (file-remote-p dir))
                       (project-current nil dir))))
    (expand-file-name (project-root pr))))

(defun my/speedbar--git-project-p (root)
  "Return non-nil if the project at ROOT is under Git."
  (eq (nth 1 (project-try-vc root)) 'Git))

(defun my/speedbar--list-command (root)
  "Return the command printing the files of the project at ROOT, NUL-separated.
Under Git these are the tracked files and the untracked ones that aren't
ignored, otherwise the project's own file list."
  (if (my/speedbar--git-project-p root)
      ;; Git can't list untracked files and recurse into submodules at once.
      '("sh" "-c" "git ls-files -z --recurse-submodules &&
git ls-files -z --others --exclude-standard")
    (require 'projectile)
    (let ((default-directory root))
      (list shell-file-name shell-command-switch
            (projectile-get-ext-command (projectile-project-vcs root))))))

(defun my/speedbar--list-files (root stamp)
  "List the files of the project at ROOT in the background.
STAMP is stored with the result."
  (unless (gethash root my/speedbar--listers)
    (let ((default-directory root))
      (puthash root
               (make-process
                :name "speedbar-files"
                :buffer (generate-new-buffer " *speedbar-files*")
                :command (my/speedbar--list-command root)
                :connection-type 'pipe
                :noquery t
                :stderr (get-buffer-create " *speedbar-files-errors*")
                :sentinel (lambda (process _event)
                            (unless (process-live-p process)
                              (my/speedbar--files-listed root stamp process))))
               my/speedbar--listers))))

(defun my/speedbar--add-files (root names filter files dirs done)
  "Add NAMES under ROOT to the tables FILES and DIRS, then call DONE.
If FILTER is non-nil, leave out what Projectile ignores.  Work in chunks
from a timer so that Emacs stays responsive in large projects."
  (let ((chunk (seq-take names 2000))
        (rest (nthcdr 2000 names)))
    (when filter
      (setq chunk (projectile-remove-ignored chunk root)))
    (dolist (name chunk)
      (let* ((file (concat root (string-remove-prefix "./" name)))
             (dir (file-name-directory file)))
        (puthash file t files)
        (while (and (length> dir (length root))
                    (not (gethash dir dirs)))
          (puthash dir t dirs)
          (setq dir (file-name-directory (directory-file-name dir))))))
    (if rest
        (run-with-timer 0.01 nil #'my/speedbar--add-files
                        root rest filter files dirs done)
      (funcall done))))

(defun my/speedbar--files-listed (root stamp process)
  "Cache what PROCESS listed for ROOT."
  (let ((files (make-hash-table :test #'equal))
        (dirs (make-hash-table :test #'equal))
        (names (with-current-buffer (process-buffer process)
                 (split-string (buffer-string) "\0" t))))
    (kill-buffer (process-buffer process))
    ;; Outside Git, hide what Projectile would.
    (my/speedbar--add-files
     root names (not (my/speedbar--git-project-p root)) files dirs
     (lambda () (my/speedbar--update-cache root stamp files dirs)))))

(defun my/speedbar--update-cache (root stamp files dirs)
  "Cache FILES and DIRS for ROOT, and redraw speedbar if that changed."
  (let ((old (gethash root my/speedbar--cache))
        (shown (and my/speedbar-project-view-p
                    (equal root my/speedbar--project-root))))
    (remhash root my/speedbar--listers)
    (if (zerop (hash-table-count files))
        (progn
          (remhash root my/speedbar--cache)
          (message "No project files in %s" root)
          (when shown (my/speedbar-project-view-exit-h)))
      (puthash root (list stamp files dirs) my/speedbar--cache)
      (when (and shown
                 (not (and old
                           (= (hash-table-count files)
                              (hash-table-count (nth 1 old)))
                           (cl-loop for file being the hash-keys of files
                                    always (gethash file (nth 1 old))))))
        (my/speedbar--redraw)))))

(defun my/speedbar--redraw ()
  "Draw the speedbar tree anew and highlight the current file."
  (when (speedbar-window--live-p)
    (let* ((browsing (eq (selected-window) speedbar--window))
           (window (if browsing
                       (get-mru-window nil nil t)
                     (selected-window)))
           ;; Not a manual refresh, even if that was the last command.
           (this-command nil))
      (with-selected-window speedbar--window
        (let ((at-point (ignore-errors (speedbar-line-file))))
          ;; Keeping `speedbar-shown-directories' keeps folders open.
          (setq speedbar-full-text-cache nil
                speedbar-directory-contents-alist nil
                speedbar-last-selected-file nil)
          (speedbar-update-directory-contents)
          (when window
            (with-selected-window window (speedbar-stealthy-updates)))
          ;; Stay put if the user was browsing the tree.
          (if (and browsing
                   at-point
                   (if (file-directory-p at-point)
                       ;; It only finds a directory given as one.
                       (speedbar-goto-this-file
                        (file-name-as-directory at-point))
                     (speedbar-find-selected-file at-point)))
              (speedbar-position-cursor-on-line)
            (goto-char (window-point))
            (my/speedbar--skip-root-line))
          ;; The drawing left it on the top line.
          (set-window-point speedbar--window (point))
          (my/speedbar--highlight-line))))))

(defun my/speedbar--listing (root)
  "Return (STAMP FILES DIRS) for the files to show under ROOT, or nil.
If the list is missing or out of date, start a new listing and return
what is known so far."
  (let ((stamp (file-attribute-modification-time
                (file-attributes (expand-file-name ".git/index" root))))
        (entry (gethash root my/speedbar--cache)))
    (unless (and entry (equal (car entry) stamp))
      (my/speedbar--list-files root stamp))
    entry))

(defun my/speedbar--quick-filter (root directory lists)
  "Narrow LISTS, the directories and files of DIRECTORY, using fd.
This stands in until the project at ROOT has been listed.  Unlike that
listing it looks at one level only, so it is quick in any project."
  (with-demoted-errors "Speedbar: %S"
    (let* ((default-directory directory)
           ;; fd ends directory names with a slash.
           (names (process-lines "fd" "." "--hidden" "--max-depth" "1"
                                 "--exclude" ".git" "--strip-cwd-prefix"
                                 "--color" "never")))
      ;; Outside Git, hide what Projectile would.
      (unless (my/speedbar--git-project-p root)
        (require 'projectile)
        (let ((prefix (substring directory (length root))))
          (setq names (mapcar (lambda (name) (substring name (length prefix)))
                              (projectile-remove-ignored
                               (mapcar (lambda (name) (concat prefix name)) names)
                               root)))))
      (let ((keep (mapcar #'directory-file-name names)))
        (setq lists (mapcar (lambda (list)
                              (seq-filter (lambda (name) (member name keep)) list))
                            lists)))))
  lists)

(defadvice! my/speedbar-project-file-lists-a (fn directory)
  "In the project view, drop what the project doesn't list."
  :around #'speedbar-file-lists
  (let ((result (funcall fn directory)))
    (if (not my/speedbar-project-view-p)
        result
      (let ((listing (my/speedbar--listing my/speedbar--project-root))
            (dir (file-name-as-directory (expand-file-name directory))))
        (if (not listing)
            (my/speedbar--quick-filter my/speedbar--project-root dir result)
          (list (seq-filter (lambda (d) (gethash (concat dir d "/") (nth 2 listing)))
                            (car result))
                (seq-filter (lambda (f) (gethash (concat dir f) (nth 1 listing)))
                            (cadr result))))))))

(defun my/speedbar--switch-root ()
  "Return the project root to draw for the current buffer, or nil to do nothing.
Nil when the buffer is outside any project or in the project already shown."
  (let ((root (my/speedbar--root-of default-directory)))
    (and root
         (not (and (equal root my/speedbar--project-root)
                   (seq-some (lambda (d) (string-prefix-p root d))
                             speedbar-shown-directories)))
         root)))

(defun my/speedbar--draw (fn args)
  "Apply FN, which draws the tree, to ARGS.
In the project view, always draw the root of the buffer's project."
  (cond ((not my/speedbar-project-view-p)
         (apply fn args))
        ((eq (current-buffer) speedbar-buffer)
         ;; Directory navigation sets our `default-directory'; honor it unless
         ;; it leaves the project.  A `setq', not a `let': speedbar resolves row
         ;; paths against it, so it must stay at the directory drawn.
         (unless (string-prefix-p my/speedbar--project-root
                                  (expand-file-name default-directory))
           (setq default-directory my/speedbar--project-root))
         (apply fn args))
        ((when-let* ((root (my/speedbar--switch-root)))
           (setq my/speedbar--project-root root)
           (let ((default-directory root))
             (apply fn args))))))

(defadvice! my/speedbar-update-localized-a (fn &rest args)
  "In the project view, ignore buffer switches that stay in the shown project."
  :around #'speedbar-update-localized-contents
  (when (or (not my/speedbar-project-view-p)
            (eq (current-buffer) speedbar-buffer)
            (my/speedbar--switch-root))
    (apply fn args)))

(defun my/speedbar-project-view-exit-h (&rest _)
  "Leave the project view."
  (when my/speedbar-project-view-p
    (setq my/speedbar-project-view-p nil
          speedbar-full-text-cache nil
          speedbar-shown-directories nil)))

(defadvice! my/speedbar-refresh-a (&rest _)
  "Mark cached git state stale; on a manual refresh, list the files again."
  :before #'speedbar-refresh
  (my/speedbar--git-invalidate)
  (when-let* (((eq this-command 'speedbar-refresh))
              (entry (gethash my/speedbar--project-root my/speedbar--cache)))
    ;; Matches no stamp.  The old list stays on screen meanwhile.
    (setcar entry t)))

(defun my/speedbar-project-view ()
  "Show only the current project's files in speedbar.
Under version control, ignored files are left out."
  (interactive)
  (unless (derived-mode-p 'speedbar-mode)
    (user-error "Not in a speedbar buffer"))
  (let* ((mru (get-mru-window nil nil t))
         (root (or (and mru (my/speedbar--root-of
                             (buffer-local-value 'default-directory
                                                 (window-buffer mru))))
                   (my/speedbar--root-of default-directory)
                   (user-error "Not in a project"))))
    (unless (equal speedbar-initial-expansion-list-name "files")
      (speedbar-change-initial-expansion-list "files"))
    (setq my/speedbar--project-root root
          default-directory root
          my/speedbar-project-view-p t
          speedbar-full-text-cache nil
          speedbar-shown-directories nil)
    (speedbar-refresh)
    ;; Highlight the current file now, not only after leaving speedbar.
    (when (and mru (not (eq mru (selected-window))))
      (setq speedbar-last-selected-file nil)
      (with-selected-window mru (speedbar-stealthy-updates)))))

;;; Opening and switching views

(defun my/speedbar--skip-root-line ()
  "Move off the hidden root line, to the first entry's name."
  (when (invisible-p (point))
    (forward-line 1))
  (speedbar-position-cursor-on-line)
  (my/speedbar--highlight-line))

(defun my/speedbar--show-file (window)
  "In the files view, highlight WINDOW's file in its directory.
Speedbar only follows files while another window is selected."
  (when-let* (((speedbar-window--live-p))
              (file (buffer-file-name (window-buffer window))))
    (with-current-buffer speedbar-buffer
      (setq default-directory (file-name-directory file))
      (speedbar-refresh)
      (setq speedbar-last-selected-file nil)
      (with-selected-window window (speedbar-stealthy-updates)))))

(defadvice! my/speedbar-leave-project-view-a (&rest _)
  :before #'speedbar-change-initial-expansion-list
  (my/speedbar-project-view-exit-h))

(defadvice! my/speedbar-show-current-file-a (view)
  "Highlight the current file after switching to the files VIEW."
  :after #'speedbar-change-initial-expansion-list
  (when (equal view "files")
    (my/speedbar--show-file (get-mru-window nil nil t))))

(defadvice! my/speedbar-window-open-a (&rest _)
  "Focus a newly opened speedbar window and pick its view.
A file in a project gets the project view; any other file leaves it."
  :after #'speedbar-window-mode
  (when (speedbar-window--live-p)
    (let ((file (buffer-file-name))
          (origin (selected-window)))
      (select-window speedbar--window)
      (when file
        (if (my/speedbar--root-of (file-name-directory file))
            (my/speedbar-project-view)
          (my/speedbar-project-view-exit-h))
        ;; The project view highlights the current file itself.
        (unless my/speedbar-project-view-p
          (my/speedbar--show-file origin)))
      ;; Without a current file, point is left on the hidden root line.
      (my/speedbar--skip-root-line))))

(defadvice! my/speedbar-show-project-a (&rest _)
  "Open speedbar on the current project, keeping the selected window."
  :after #'+workspaces-switch-to-project-h
  :after #'project-switch-project
  (require 'speedbar)
  (let ((origin (selected-window)))
    ;; Never let a failure here break the project switch itself.
    (with-demoted-errors "Speedbar: %S"
      (unless (speedbar-window--live-p)
        (speedbar-window-mode 1))
      (select-window speedbar--window)
      (my/speedbar-project-view)
      (my/speedbar--skip-root-line))
    (select-window origin)))

;;; Git state
;; Overlays, so they layer over the current-file highlight speedbar puts on the
;; name with text properties.

(defvar my/speedbar--git-cache nil
  "Cache of (ROOT FRESH HASH).
HASH maps absolute file names under ROOT to a git state.")

(defvar my/speedbar--git-process nil
  "The latest `git status' process.")

(defun my/speedbar--git-invalidate ()
  "Mark the git state stale, abandoning any fetch under way."
  (when (process-live-p my/speedbar--git-process)
    (delete-process my/speedbar--git-process))
  (setq my/speedbar--git-process nil)
  (when my/speedbar--git-cache
    (setf (nth 1 my/speedbar--git-cache) nil)))

(defun my/speedbar--git-type (state)
  "Return the `diff-hl' change type for git STATE."
  (pcase state
    ('added 'insert)
    ('untracked 'unknown)
    ('ignored 'ignored)
    (_ 'change)))

(defun my/speedbar--parse-git-status (top)
  "Parse the porcelain output in the current buffer, for the repository at TOP.
Return a hash of file name -> git state.  As in Treemacs, the directories
containing changes count as modified.  A directory that is untracked or ignored
as a whole keeps its trailing slash."
  (let ((states (make-hash-table :test #'equal))
        (entries (split-string (buffer-string) "\0" t)))
    (while entries
      (let* ((entry (pop entries))
             (xy (substring entry 0 2))
             (file (concat top (substring entry 3)))
             (state (if (member xy '("AA" "DD"))
                        'conflict
                      (pcase (aref (string-trim-left xy) 0)
                        (?U 'conflict)
                        (?? 'untracked)
                        (?! 'ignored)
                        (?A 'added)
                        (?R 'renamed)
                        (_ 'modified)))))
        ;; The old name of a rename or copy follows.
        (when (string-match-p "[RC]" xy)
          (pop entries))
        (puthash file state states)
        (unless (eq state 'ignored)
          (let ((dir (directory-file-name
                      (file-name-directory (directory-file-name file))))
                (type (my/speedbar--git-type state)))
            (while (string-prefix-p top dir)
              (puthash dir 'modified states)
              ;; As in Dired, a folder's icon is that of its changes if they
              ;; are all of one type.
              (let ((old (gethash (list dir) states type)))
                (puthash (list dir) (if (eq old type) type 'change) states))
              (setq dir (directory-file-name (file-name-directory dir))))))))
    states))

(defun my/speedbar--state-of (file states)
  "Return the git state of FILE according to STATES."
  (or (gethash file states)
      ;; It is, or lies in, an untracked or ignored directory.
      (let ((dir (file-name-as-directory file))
            state)
        (while (and dir (not (setq state (gethash dir states))))
          (let ((parent (file-name-directory (directory-file-name dir))))
            (setq dir (and (not (equal parent dir)) parent))))
        state)))

(defun my/speedbar--fetch-git-status (root)
  "Run `git status' for ROOT in the background, then recolor speedbar."
  (unless (and (process-live-p my/speedbar--git-process)
               (equal (process-get my/speedbar--git-process 'root) root))
    (my/speedbar--git-invalidate)
    (require 'vc-git)
    (let ((default-directory root)
          ;; Porcelain paths are relative to the repository, not to ROOT.
          (top (expand-file-name (or (vc-git-root root) root))))
      (setq my/speedbar--git-process
            (make-process
             :name "speedbar-git-status"
             :buffer (generate-new-buffer " *speedbar-git-status*")
             ;; No optional locks: don't get in the way of the user's git.
             :command '("git" "--no-optional-locks" "status"
                        "--porcelain=v1" "-z" "--ignored=matching" ".")
             :connection-type 'pipe
             :noquery t
             :stderr (get-buffer-create " *speedbar-files-errors*")
             :sentinel
             (lambda (process _event)
               (unless (process-live-p process)
                 (when (eq process my/speedbar--git-process)
                   (setq my/speedbar--git-cache
                         (list root t
                               (with-current-buffer (process-buffer process)
                                 (if (zerop (process-exit-status process))
                                     (my/speedbar--parse-git-status top)
                                   (make-hash-table :test #'equal)))))
                   (my/speedbar--colorize))
                 (kill-buffer (process-buffer process))))))
      (process-put my/speedbar--git-process 'root root))))

(defun my/speedbar--git-states (root)
  "Return the git states of the files under ROOT, or nil if not known yet.
If they are unknown or stale, fetch them in the background."
  (pcase-let ((`(,cached ,fresh ,states) my/speedbar--git-cache))
    (unless (and fresh (equal cached root))
      (my/speedbar--fetch-git-status root))
    (and (equal cached root) states)))

(defun my/speedbar--graphic-p ()
  "Return non-nil if speedbar is shown on a graphical display."
  (when-let* ((window (get-buffer-window speedbar-buffer t)))
    (display-graphic-p (window-frame window))))

(defun my/speedbar--fringe (type barred)
  "Return a fringe indicator for change TYPE, with the highlight bar if BARRED.
TYPE may be nil.  A fringe row holds only one bitmap, so the bar and the icon
are drawn as one: the bar in the leftmost 3px, the 9px icon after a 1px gap."
  (let ((name (intern (format "my/speedbar-%s%s" type (if barred "-bar" "")))))
    (unless (fringe-bitmap-p name)
      ;; Taller than any line, so that the bar fills it.
      (let ((rows (make-vector 200 (if barred #b1110000000000 0)))
            (i 95))
        (dolist (row (alist-get type my/vc-bitmaps))
          (aset rows i (logior (aref rows i) row))
          (setq i (1+ i)))
        (define-fringe-bitmap name rows nil 13)))
    (propertize " " 'display
                `(left-fringe ,name
                              ,(if (and type (not barred))
                                   (diff-hl-dired-face-from-type type nil)
                                 'default)))))

(defun my/speedbar--git-icon (type)
  "Return the indicator for change TYPE, as Dired shows it on this display."
  (if (my/speedbar--graphic-p)
      (progn
        (require 'diff-hl-dired)
        (my/speedbar--fringe type nil))
    (require 'diff-hl-margin)
    (cdr (assoc (cons type 'left) (diff-hl-margin-spec-cache)))))

(defun my/speedbar--set-gutter ()
  "Make room at the left of speedbar for the git icons and the highlight bar."
  (let ((graphic (my/speedbar--graphic-p)))
    ;; A gap before the names; in a terminal, the icon and then the gap.
    (setq left-margin-width (if graphic 1 2)
          left-fringe-width 13
          fringes-outside-margins t))
  ;; A window takes up new settings only when told to.
  (dolist (window (get-buffer-window-list speedbar-buffer nil t))
    (unless (eql (car (window-margins window)) left-margin-width)
      (set-window-margins window left-margin-width))
    (set-window-fringes window left-fringe-width nil t)))

(defun my/speedbar--mark-row (beg end file state states)
  "Color the name between BEG and END and give FILE's row the icon for STATE.
STATES is the table STATE came from."
  (let ((ov (make-overlay beg end nil t)))
    (overlay-put ov 'my/speedbar-status t)
    (overlay-put ov 'evaporate t)
    (overlay-put ov 'priority 10)
    (overlay-put ov 'face (intern (format "treemacs-git-%s-face" state))))
  ;; Not at the line start: redisplay skips the string there on the first row,
  ;; inside the run of invisible text.
  (let* ((start (save-excursion
                  (goto-char beg)
                  (beginning-of-line)
                  (while (invisible-p (point))
                    (forward-char))
                  (point)))
         (icon (make-overlay start (1+ start)))
         ;; Folders with changes have their own type.
         (type (or (gethash (list file) states)
                   (my/speedbar--git-type state))))
    (overlay-put icon 'my/speedbar-status t)
    (overlay-put icon 'my/speedbar-type type)
    (overlay-put icon 'evaporate t)
    (overlay-put icon 'before-string (my/speedbar--git-icon type))))

(defun my/speedbar--colorize ()
  "Mark the names in speedbar by their git state.
They get the Treemacs text colors and the Dirvish icons on the left."
  (when (buffer-live-p speedbar-buffer)
    (with-current-buffer speedbar-buffer
      (remove-overlays (point-min) (point-max) 'my/speedbar-status t)
      (my/speedbar--set-gutter)
      (when-let* ((root (if my/speedbar-project-view-p
                            my/speedbar--project-root
                          (require 'vc-git)
                          (when-let* ((top (vc-git-root default-directory)))
                            (expand-file-name top))))
                  (states (my/speedbar--git-states root)))
        (require 'treemacs-faces)
        (save-excursion
          (goto-char (point-min))
          (while-let ((match (text-property-search-forward
                              'speedbar-function
                              '(speedbar-find-file speedbar-dir-follow)
                              (lambda (names name) (memq name names)))))
            (when-let* ((beg (prop-match-beginning match))
                        (file (save-excursion (goto-char beg) (speedbar-line-file)))
                        (file (expand-file-name file))
                        (state (my/speedbar--state-of file states)))
              (my/speedbar--mark-row beg (prop-match-end match)
                                     file state states))))
        (my/speedbar--draw-bar-h)))))

(defun my/speedbar-colorize-after-save-h ()
  "Refresh speedbar's git colors after a file is saved."
  (when (and buffer-file-name
             (when-let* ((root (car my/speedbar--git-cache)))
               (string-prefix-p root (expand-file-name buffer-file-name))))
    (my/speedbar--git-invalidate)
    (my/speedbar--colorize)))

(defun my/speedbar-list-new-file-h ()
  "List the project again if the current file is missing from the project view.
Creating an untracked file leaves the Git index, and so the cache stamp, as is."
  (when (and my/speedbar-project-view-p buffer-file-name)
    (when-let* ((root my/speedbar--project-root)
                (entry (gethash root my/speedbar--cache))
                (file (expand-file-name buffer-file-name))
                ((string-prefix-p root file))
                ((not (gethash file (nth 1 entry))))
                ((file-exists-p file)))
      ;; Matches no stamp.
      (setcar entry t)
      (my/speedbar--listing root))))

;;; Line highlight
;; Like Treemacs, mark the whole row of the current file, with a bar on the
;; left in graphical frames.  A terminal has no room for it beside the git icon.

(defvar my/speedbar--barred nil
  "The git icon overlay currently drawn with the highlight bar.")

(defun my/speedbar--draw-bar-h ()
  "Put the highlight bar on the highlighted row."
  (when (buffer-live-p speedbar-buffer)
    (with-current-buffer speedbar-buffer
      (when (and (overlayp hl-line-overlay) (overlay-buffer hl-line-overlay))
        (let* ((graphic (my/speedbar--graphic-p))
               (icon (and graphic
                          (seq-find (lambda (ov)
                                      (overlay-get ov 'my/speedbar-type))
                                    (overlays-in
                                     (overlay-start hl-line-overlay)
                                     (overlay-end hl-line-overlay))))))
          (when (and (overlayp my/speedbar--barred)
                     (overlay-buffer my/speedbar--barred))
            (overlay-put my/speedbar--barred 'before-string
                         (my/speedbar--git-icon
                          (overlay-get my/speedbar--barred 'my/speedbar-type))))
          (setq my/speedbar--barred icon)
          (when icon
            (overlay-put icon 'before-string
                         (my/speedbar--fringe
                          (overlay-get icon 'my/speedbar-type) t)))
          ;; A row with an icon gets the bar along with it, above.
          (overlay-put hl-line-overlay 'before-string
                       (and graphic (not icon)
                            (my/speedbar--fringe nil t))))))))

(defun my/speedbar--highlight-line ()
  "Move the line highlight to the speedbar window's point.
`hl-line-mode' only does so after commands, but speedbar uses a timer."
  (when (speedbar-window--live-p)
    (with-current-buffer speedbar-buffer
      (save-excursion
        (goto-char (window-point speedbar--window))
        (hl-line-highlight)
        (my/speedbar--draw-bar-h)))))

;;; Drawing and following the current file

;; A redraw erases the buffer and restores the old scroll position, which no
;; longer matches the new contents.  Start from the top instead.  An in-place
;; expansion doesn't erase anything and keeps its position.
(defun my/speedbar--from-top (fn)
  "Call FN; if it redrew the speedbar buffer, scroll to the top."
  (if (not (buffer-live-p speedbar-buffer))
      (funcall fn)
    (let ((token (list nil)))
      ;; FN doesn't say whether it erased the buffer.  Stamp the first
      ;; character: if the stamp is gone afterwards, it did.
      (with-current-buffer speedbar-buffer
        (when (> (point-max) (point-min))
          (with-silent-modifications
            (put-text-property (point-min) (1+ (point-min))
                               'my/redraw-token token))))
      ;; FN leaves the speedbar buffer current, but the current-file update
      ;; later in the same timer tick reads `buffer-file-name' from here.
      (save-current-buffer (funcall fn))
      (with-current-buffer speedbar-buffer
        (unless (eq (get-text-property (point-min) 'my/redraw-token) token)
          (goto-char (point-min))
          (when-let* ((win (get-buffer-window speedbar-buffer 0)))
            (set-window-point win (point-min))
            (set-window-start win (point-min))))))))

(defadvice! my/speedbar-update-contents-a (fn &rest args)
  "Draw the tree, then mark and highlight its rows."
  :around #'speedbar-update-directory-contents
  (my/speedbar--from-top (lambda ()
                           (my/speedbar--draw fn args)
                           (my/speedbar--colorize)))
  (my/speedbar--highlight-line))

;; In window mode the speedbar window isn't selected, so moving point to the
;; newly current file doesn't scroll it; recenter when the file isn't in view.
(defun my/speedbar--reveal (fn args)
  "Apply FN to ARGS; if the current file changed, scroll speedbar to its row.
In the project view, first open the folders above the new file."
  (let ((before speedbar-last-selected-file)
        (file (buffer-file-name (window-buffer))))
    ;; Only on a change, so that a folder closed by hand stays closed.
    (when (and my/speedbar-project-view-p file (not (equal file before)))
      (with-current-buffer speedbar-buffer
        (let ((dir (file-name-as-directory (expand-file-name default-directory)))
              (file (expand-file-name file)))
          (when (string-prefix-p dir file)
            (dolist (part (butlast (split-string (substring file (length dir)) "/" t)))
              (setq dir (concat dir part "/"))
              (when (and (not (member dir speedbar-shown-directories))
                         (ignore-errors (speedbar-directory-line dir)))
                (speedbar-expand-line)))))))
    (prog1 (apply fn args)
      ;; Also without a change, to bring the line highlight back after browsing.
      (when (and speedbar-last-selected-file
                 (speedbar-window--live-p)
                 (not (eq (selected-window) speedbar--window)))
        (save-current-buffer
          (when (speedbar-find-selected-file speedbar-last-selected-file)
            (speedbar-position-cursor-on-line)
            (let ((changed (not (equal before speedbar-last-selected-file)))
                  (visible (pos-visible-in-window-p (point) speedbar--window)))
              ;; Don't pull the window back if it was scrolled away.
              (when (or changed visible)
                (set-window-point speedbar--window (point)))
              (when (and changed (not visible))
                (with-selected-window speedbar--window (recenter))))))))))

(defun my/speedbar--decorate (&rest _)
  "Mark the rows by git state and highlight the current one."
  (my/speedbar--colorize)
  (my/speedbar--highlight-line))

(defadvice! my/speedbar-update-current-file-a (fn &rest args)
  :around #'speedbar-update-current-file
  ;; `speedbar-stealthy-updates' needs FN's return value.
  (prog1 (my/speedbar--reveal fn args)
    (my/speedbar--decorate)))

(advice-add 'speedbar-expand-line :after #'my/speedbar--decorate)

;;; Root header
;; Show the directory as clickable breadcrumbs in a fixed header line, like
;; Dirvish, in place of speedbar's root path line.

(defun my/speedbar--header ()
  "Return breadcrumbs for the directory speedbar shows."
  (let* ((dir (abbreviate-file-name default-directory))
         (prefix (if (string-prefix-p "/" dir) "/" ""))
         (sep (format " %s " (if (require 'nerd-icons nil t)
                                 (nerd-icons-faicon "nf-fa-angle_right")
                               ">")))
         (crumbs
          (mapcar
           (lambda (part)
             (setq prefix (concat prefix part "/"))
             (let ((target (expand-file-name prefix)))
               (propertize
                (string-replace "%" "%%" part)
                'mouse-face 'highlight
                'local-map (define-keymap
                             "<header-line> <mouse-1>"
                             (lambda (event)
                               (interactive "e")
                               (with-selected-window (posn-window (event-start event))
                                 (speedbar-directory-buttons-follow nil target nil)))))))
           (split-string dir "/" t))))
    ;; Drop outer directories until the current one fits.
    (while (and (cdr crumbs)
                (>= (string-width (string-join crumbs sep)) (1- (window-width))))
      (pop crumbs))
    (concat " " (string-join crumbs sep))))

(defadvice! my/speedbar-header-line-a (&rest _)
  "Show the header line in the files view only."
  :after #'speedbar-reconfigure-keymaps
  (with-current-buffer speedbar-buffer
    (setq header-line-format
          (and (equal speedbar-initial-expansion-list-name "files")
               '(:eval (my/speedbar--header))))))

(defadvice! my/speedbar-hide-root-line-a (fn &rest args)
  "Hide the root path line."
  :around #'speedbar-directory-buttons
  (let ((start (point)))
    (prog1 (apply fn args)
      (put-text-property start (point) 'invisible t))))

;;; Section labels
;; "Active Buffers:" and "Scratch Buffers:" of the buffer view.

(defvar speedbar-use-images)

(defadvice! my/speedbar-separator-a (fn text)
  "Style the section label TEXT like the header line."
  :around #'speedbar-insert-separator
  (let ((start (point))
        ;; Without the icon FN puts in front.
        (speedbar-use-images nil))
    (funcall fn (concat " " text))
    ;; An overlay, so the line highlight doesn't cover it.
    (let ((ov (make-overlay start (point))))
      (overlay-put ov 'face 'speedbar-separator-face)
      (overlay-put ov 'evaporate t))))

;;; Window number and bindings
;; 0 is the sidebar's: `SPC 0', and `0' in the `winum' window commands.

(defun my/speedbar-winum-number ()
  "Return 0 if the current buffer is speedbar's, for `winum-assign-functions'."
  (and (derived-mode-p 'speedbar-mode) 0))

(after! winum
  (add-to-list 'winum-assign-functions #'my/speedbar-winum-number))

(defun my/speedbar-select-sidebar ()
  "Select the speedbar window if there is one, otherwise the Treemacs one."
  (interactive)
  (if (and (fboundp 'speedbar-window--live-p) (speedbar-window--live-p))
      (select-window speedbar--window)
    (treemacs-select-window)))

(map! :leader
      :desc "Project sidebar" :n "0" #'my/speedbar-select-sidebar
      :desc "Project sidebar" "o p" #'speedbar-window-mode)

;;; Setup

(defun my/speedbar-setup-buffer-h ()
  (setq-local dframe-help-echo-function #'my/speedbar-help-echo
              ;; Keep the highlight while another window is selected.
              hl-line-sticky-flag t)
  (hl-line-mode 1)
  ;; After `hl-line-mode' has moved the highlight.
  (add-hook 'post-command-hook #'my/speedbar--draw-bar-h 90 t)
  ;; Treemacs keeps the text colors of the highlighted row; drop the theme's
  ;; own for the current file.
  (face-remap-set-base 'speedbar-selected-face 'speedbar-file-face)
  ;; Draw the buffer view's section labels like the header line.
  (face-remap-set-base 'speedbar-separator-face
                       '(:inherit header-line :extend t))
  ;; Nor does Treemacs use bold.
  (dolist (face '(speedbar-directory-face speedbar-file-face
                  speedbar-button-face speedbar-tag-face))
    (face-remap-add-relative face :weight 'normal)))

(defadvice! my/speedbar-no-tags-a (fn file)
  "Turn the button of a FILE without tags into [?]."
  :around #'speedbar-fetch-dynamic-tags
  ;; Imenu returns just ("*Rescan*"), which speedbar treats as a real list.
  (let ((result (funcall fn file)))
    (if (seq-every-p (lambda (e) (or (null e) (equal (car-safe e) "*Rescan*")))
                     (cdr result))
        (ignore (message "No tags in %s" (file-name-nondirectory file)))
      result)))

;; Follow the current file sooner than `dframe-update-speed', which other dframe
;; users share.
(defadvice! my/speedbar-timer-a (args)
  :filter-args #'speedbar-set-timer
  (if (car args) '(0.2) args))

(after! speedbar
  ;; The stock `dframe-help-echo' reads `dframe-help-echo-function' in whatever
  ;; buffer is current, so set it globally too, not only speedbar-locally.
  (setq-default dframe-help-echo-function #'my/speedbar-help-echo)
  (setq speedbar-show-unknown-files t
        ;; Follow the current file in terminal frames too; off there by default.
        speedbar-update-flag t
        speedbar-obj-do-check nil
        speedbar-vc-do-check nil
        speedbar-prefer-window t
        speedbar-window-side 'right
        speedbar--window-width 48
        speedbar-window-max-width 128)

  (add-hook 'speedbar-mode-hook #'my/speedbar-setup-buffer-h)
  (add-hook 'after-save-hook #'my/speedbar-colorize-after-save-h)
  (add-hook! '(after-save-hook find-file-hook) #'my/speedbar-list-new-file-h)

  ;; `evil-collection' covers most keys, but not these.
  (map! :map speedbar-mode-map
        :n "q"  #'speedbar-close
        :n "ZQ" #'speedbar-close
        :n "p"  #'my/speedbar-project-view)

  (let ((on-entry '(save-excursion
                     (beginning-of-line)
                     (looking-at "[0-9]+: *[[<]"))))
    (setq speedbar-easymenu-definition-special
          (append speedbar-easymenu-definition-special
                  (list "----"
                        (vector "Copy Name" #'my/speedbar-copy-name on-entry)
                        (vector "Copy Full Path" #'my/speedbar-copy-path on-entry)))))

  ;; Without this, Markdown files can't be expanded into tags.
  (speedbar-add-supported-extension '(".md" ".markdown")))

;; Name the project in the mode line while in the project view.
(after! doom-modeline
  (doom-modeline-def-segment speedbar-name
    (if (not my/speedbar-project-view-p)
        (propertize " %b" 'face (doom-modeline-face 'doom-modeline-buffer-major-mode))
      (concat
       (propertize " project: " 'face (doom-modeline-face 'doom-modeline-buffer-major-mode))
       (propertize (string-replace
                    "%" "%%" (file-name-nondirectory
                              (directory-file-name my/speedbar--project-root)))
                   'face (doom-modeline-face 'doom-modeline-project-name)))))

  (doom-modeline-def-segment speedbar-info
    (concat
     (propertize "%l " 'face (doom-modeline-face))
     (unless my/speedbar-project-view-p
       (propertize (doom-modeline-project-name)
                   'face (doom-modeline-face 'doom-modeline-project-name))))))

;;; +speedbar.el ends here
