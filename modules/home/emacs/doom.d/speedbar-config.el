;;; speedbar-config.el --- Speedbar customizations -*- lexical-binding: t -*-

;; Author: Benjamin Leis

;;; Commentary:

;; Window focus, nerd-icons glyphs, a git-tracked "project view" (`p', and
;; automatic when opened from a project file), tooltips, file following and key
;; bindings for the built-in speedbar.

;;; Code:

;;; Info, tooltips and copying

(defun my-speedbar--file-type (file)
  "Describe FILE's type: \"directory\", else its mode or extension."
  (if (file-directory-p file)
      "directory"
    (let* ((mode (assoc-default file auto-mode-alist #'string-match))
           (mode (if (consp mode) (car mode) mode))
           (ext (file-name-extension file)))
      (or (and mode (symbolp mode)
               (not (eq mode 'ignore))
               (upcase-initials
                (replace-regexp-in-string
                 "-" " "
                 (replace-regexp-in-string
                  "\\(-ts\\)?-mode\\'" "" (symbol-name mode)))))
          (and ext (concat "." ext " file"))
          "unknown"))))

(defun my-speedbar-help-echo ()
  "Return the item info, plus file type, for the speedbar row at point."
  (let ((info (speedbar-item-info))
        (file (speedbar-line-file)))
    (if (and info file)
        (format "%s\nType: %s" info (my-speedbar--file-type file))
      info)))

(defun my-speedbar-item-info-vc (orig &optional filename)
  "Add the file's `vc-state' to the info ORIG shows for FILENAME."
  (when-let* ((info (funcall orig filename)))
    (let* ((item (or filename (speedbar-line-file)))
           (state (and (not (file-remote-p item))
                       (not (file-directory-p item))
                       (ignore-errors (vc-state item)))))
      (if state (dframe-message "%s  [vc: %s]" info state) info))))

(defun my-speedbar-copy-path (&optional name-only)
  "Copy the current line's full path, or with NAME-ONLY just its name."
  (interactive)
  (let* ((path (directory-file-name
                (or (speedbar-line-file)
                    (user-error "No file or directory on this line"))))
         (text (if name-only (file-name-nondirectory path) path)))
    (kill-new text)
    (message "Copied: %s" text)))

(defun my-speedbar-copy-name ()
  "Copy the name of the current line's file or directory."
  (interactive)
  (my-speedbar-copy-path t))

;;; Icons

(defface my-speedbar-dir-icon '((t :inherit dired-directory))
  "Face for speedbar directory glyphs."
  :group 'speedbar)

(defface my-speedbar-file-icon '((t :inherit default :height 1.2))
  "Face for speedbar file glyphs."
  :group 'speedbar)

(defun my-speedbar-glyph (orig start length)
  "Show a nerd-icons folder or file for its marker, else defer to ORIG."
  (let ((spec (pcase (buffer-substring-no-properties start (+ start length))
                ("<+>" '("nf-md-folder" . my-speedbar-dir-icon))
                ("<->" '("nf-md-folder_open" . my-speedbar-dir-icon))
                ("< >" '("nf-md-folder_outline" . my-speedbar-dir-icon))
                ((or "[ ]" "[?]") '("nf-md-file" . my-speedbar-file-icon))
                ((or "[+]" "[-]") '("nf-md-note_plus" . my-speedbar-file-icon)))))
    (if (and spec (require 'nerd-icons nil t))
        (add-text-properties
         start (+ start length)
         (list 'display (nerd-icons-mdicon (car spec) :face (cdr spec))
               'face nil
               'rear-nonsticky '(display face)))
      (funcall orig start length))))

;;; Project view
;; Only the tracked files (outside version control, the project's files) of the
;; current project.el or Projectile project.  `p' enters it; `f' (or any other
;; view) leaves it.

(defvar my-speedbar-project-view-p nil
  "Non-nil while speedbar shows only the tracked files of a project.")

(defvar my-speedbar--project-root nil
  "Root directory shown by the speedbar project view.")

(defvar my-speedbar--tracked nil
  "Cache of (ROOT FILES DIRS) hash tables for the tracked files under ROOT.")

(defvar my-speedbar--git-status nil
  "Cache of (ROOT . HASH) mapping absolute file names under ROOT to a git state.")

(defun my-speedbar--root-of (dir)
  "Return the project root containing DIR, or nil."
  (when-let* ((pr (and dir (not (file-remote-p dir))
                       (project-current nil dir))))
    (expand-file-name (project-root pr))))

(defun my-speedbar--project-files (root)
  "Return the files to show for the project at ROOT, as absolute names.
Under version control these are the tracked files, whichever backend
found ROOT.  Otherwise they are the project's own file list."
  (if-let* ((vc (project-try-vc root)))
      (let ((project-vc-include-untracked nil))
        (seq-filter (lambda (file) (string-prefix-p root file))
                    (mapcar #'expand-file-name (project-files vc))))
    (when-let* ((pr (project-current nil root)))
      ;; Bypass Projectile's cache so that a refresh sees new files.
      (let ((projectile-enable-caching nil))
        (mapcar #'expand-file-name (project-files pr))))))

(defun my-speedbar--tracked (root)
  "Return (ROOT FILES DIRS) for the files to show under ROOT, or nil."
  (unless (equal (car my-speedbar--tracked) root)
    (let ((files (make-hash-table :test #'equal))
          (dirs (make-hash-table :test #'equal)))
      (dolist (file (my-speedbar--project-files root))
        (puthash file t files)
        (let ((dir (file-name-directory file)))
          (while (and (length> dir (length root))
                      (not (gethash dir dirs)))
            (puthash dir t dirs)
            (setq dir (file-name-directory (directory-file-name dir))))))
      (setq my-speedbar--tracked
            (and (> (hash-table-count files) 0) (list root files dirs)))))
  my-speedbar--tracked)

(defun my-speedbar-project-file-lists (orig directory)
  "In the project view, drop untracked files and directories from ORIG's result."
  (let ((result (funcall orig directory))
        (tracked (and my-speedbar-project-view-p
                      (my-speedbar--tracked my-speedbar--project-root))))
    (if (not tracked)
        result
      (let ((dir (file-name-as-directory (expand-file-name directory))))
        (list (seq-filter (lambda (d) (gethash (concat dir d "/") (nth 2 tracked)))
                          (car result))
              (seq-filter (lambda (f) (gethash (concat dir f) (nth 1 tracked)))
                          (cadr result)))))))

(defun my-speedbar--project-switch-root ()
  "Return the project root to draw for the current buffer, or nil to do nothing.
Nil when the buffer is outside any project or in the project already shown."
  (let ((root (my-speedbar--root-of default-directory)))
    (and root
         (not (and (equal root my-speedbar--project-root)
                   (seq-some (lambda (d) (string-prefix-p root d))
                             speedbar-shown-directories)))
         root)))

(defun my-speedbar-project-update-contents (orig &rest args)
  "In the project view, always draw the root of the buffer's project."
  (cond ((not my-speedbar-project-view-p)
         (apply orig args))
        ((eq (current-buffer) speedbar-buffer)
         ;; Directory navigation sets our `default-directory'; honor it unless
         ;; it leaves the project.  A `setq', not a `let': speedbar resolves row
         ;; paths against it, so it must stay at the directory drawn.
         (unless (string-prefix-p my-speedbar--project-root
                                  (expand-file-name default-directory))
           (setq default-directory my-speedbar--project-root))
         (apply orig args))
        ((when-let* ((root (my-speedbar--project-switch-root)))
           (setq my-speedbar--project-root root)
           (let ((default-directory root))
             (apply orig args))))))

(defun my-speedbar-project-update-localized (orig &rest args)
  "In the project view, ignore buffer switches that stay in the shown project."
  (when (or (not my-speedbar-project-view-p)
            (eq (current-buffer) speedbar-buffer)
            (my-speedbar--project-switch-root))
    (apply orig args)))

(defun my-speedbar-project-view-exit (&rest _)
  "Leave the project view."
  (when my-speedbar-project-view-p
    (setq my-speedbar-project-view-p nil
          speedbar-full-text-cache nil
          speedbar-shown-directories nil)))

(defun my-speedbar-project-refresh (&rest _)
  "Forget the cached list of tracked files so a refresh sees new ones."
  (setq my-speedbar--tracked nil
        my-speedbar--git-status nil))

(defun my-speedbar-project-view ()
  "Show only the current project's files in speedbar.
Under version control, only tracked files are shown."
  (interactive)
  (unless (derived-mode-p 'speedbar-mode)
    (user-error "Not in a speedbar buffer"))
  (let* ((mru (get-mru-window nil nil t))
         (root (or (and mru (my-speedbar--root-of
                             (buffer-local-value 'default-directory
                                                 (window-buffer mru))))
                   (my-speedbar--root-of default-directory)
                   (user-error "Not in a project"))))
    (unless (my-speedbar--tracked root)
      (user-error "No project files in %s" root))
    (unless (equal speedbar-initial-expansion-list-name "files")
      (speedbar-change-initial-expansion-list "files"))
    (setq my-speedbar--project-root root
          default-directory root
          my-speedbar-project-view-p t
          speedbar-full-text-cache nil
          speedbar-shown-directories nil)
    (speedbar-refresh)
    ;; Highlight the current file now, not only after leaving speedbar.
    (when (and mru (not (eq mru (selected-window))))
      (setq speedbar-last-selected-file nil)
      (with-selected-window mru (speedbar-stealthy-updates)))))

(defun my-speedbar--show-file (window)
  "In the files view, highlight WINDOW's file in its directory.
Speedbar only follows files while another window is selected."
  (when-let* (((speedbar-window--live-p))
              (file (buffer-file-name (window-buffer window))))
    (with-current-buffer speedbar-buffer
      (setq default-directory (file-name-directory file))
      (speedbar-refresh)
      (setq speedbar-last-selected-file nil)
      (with-selected-window window (speedbar-stealthy-updates)))))

(defun my-speedbar--files-view-shown (view)
  "Highlight the current file after switching to VIEW, if it is the files view."
  (when (equal view "files")
    (my-speedbar--show-file (get-mru-window nil nil t))))

(defun my-speedbar--skip-root-line ()
  "Move off the hidden root line, to the first entry's name."
  (when (invisible-p (point))
    (forward-line 1))
  (speedbar-position-cursor-on-line))

(defun my-speedbar-show-project (&rest _)
  "Open speedbar on the current project, keeping the selected window."
  (require 'speedbar)
  (let ((origin (selected-window)))
    ;; Never let a failure here break the project switch itself.
    (with-demoted-errors "Speedbar: %S"
      (unless (speedbar-window--live-p)
        (speedbar-window-mode 1))
      (select-window speedbar--window)
      (my-speedbar-project-view)
      (my-speedbar--skip-root-line))
    (select-window origin)))

;; Doom's Projectile switch action, and project.el's own command.
(advice-add '+workspaces-switch-to-project-h :after #'my-speedbar-show-project)
(advice-add 'project-switch-project :after #'my-speedbar-show-project)

(defun my-speedbar-window-open (&rest _)
  "Focus a newly opened speedbar window and pick its view.
A file in a project gets the project view; any other file leaves it."
  (when (speedbar-window--live-p)
    (let ((file (buffer-file-name))
          (origin (selected-window)))
      (select-window speedbar--window)
      (when file
        (if (my-speedbar--root-of (file-name-directory file))
            ;; Stay in the files view if the project has no files to list.
            (condition-case err
                (my-speedbar-project-view)
              (user-error (message "%s" (error-message-string err))))
          (my-speedbar-project-view-exit))
        ;; The project view highlights the current file itself.
        (unless my-speedbar-project-view-p
          (my-speedbar--show-file origin)))
      ;; Without a current file, point is left on the hidden root line.
      (my-speedbar--skip-root-line))))

;;; Git state colors
;; Overlays, so they layer over the current-file highlight speedbar puts on the
;; name with text properties.

(defun my-speedbar--git-status (root)
  "Return a hash of file name -> `modified', `added' or `conflict' for ROOT.
File names are absolute."
  (unless (equal (car my-speedbar--git-status) root)
    (require 'vc-git)
    (let ((states (make-hash-table :test #'equal))
          (default-directory root)
          ;; Porcelain paths are relative to the repository, not to ROOT.
          (top (expand-file-name (or (vc-git-root root) root))))
      (with-temp-buffer
        (when (zerop (process-file "git" nil '(t nil) nil
                                   "status" "--porcelain=v1" "-z" "--untracked-files=no"))
          (let ((entries (split-string (buffer-string) "\0" t)))
            (while entries
              (let* ((entry (pop entries))
                     (xy (substring entry 0 2)))
                (when (string-match-p "[RC]" xy)
                  (pop entries))
                (puthash (concat top (substring entry 3))
                         (cond ((or (string-match-p "U" xy) (member xy '("AA" "DD")))
                                'conflict)
                               ((equal xy "A ") 'added)
                               (t 'modified))
                         states))))))
      (setq my-speedbar--git-status (cons root states))))
  (cdr my-speedbar--git-status))

(defun my-speedbar--state-face (state selected)
  "Return the face for a file in git STATE.
The SELECTED file gets only the background, keeping its own foreground."
  (pcase-let* ((`(,color ,face) (alist-get state '((modified bg-changed warning)
                                                  (added bg-added success)
                                                  (conflict bg-removed error))))
               (bg (and (fboundp 'modus-themes-get-color-value)
                        (ignore-errors (modus-themes-get-color-value color)))))
    (cond (selected (and bg (list :background bg)))
          (bg (list (list :background bg) face))
          (t face))))

(defun my-speedbar--colorize (&rest _)
  "Color the file names in the project view by their git state."
  (when (and my-speedbar-project-view-p (buffer-live-p speedbar-buffer))
    (with-current-buffer speedbar-buffer
      (remove-overlays (point-min) (point-max) 'my-speedbar-status t)
      (let ((states (my-speedbar--git-status my-speedbar--project-root)))
        (save-excursion
          (goto-char (point-min))
          (while-let ((match (text-property-search-forward
                              'speedbar-function 'speedbar-find-file t)))
            (when-let* ((beg (prop-match-beginning match))
                        (file (save-excursion (goto-char beg) (speedbar-line-file)))
                        (state (gethash (expand-file-name file) states))
                        (ov (make-overlay beg (prop-match-end match) nil t)))
              (overlay-put ov 'my-speedbar-status t)
              (overlay-put ov 'evaporate t)
              (overlay-put ov 'priority 10)
              (overlay-put ov 'face
                           (my-speedbar--state-face
                            state (memq 'speedbar-selected-face
                                        (ensure-list (get-text-property beg 'face))))))))))))

(defun my-speedbar--colorize-after-save ()
  "Refresh the project view's git colors after a file is saved."
  (when (and my-speedbar-project-view-p buffer-file-name
             (string-prefix-p my-speedbar--project-root
                              (expand-file-name buffer-file-name)))
    (setq my-speedbar--git-status nil)
    (my-speedbar--colorize)))

;;; Following the current file
;; In window mode the speedbar window isn't selected, so moving point to the
;; newly current file doesn't scroll it; recenter when the file isn't in view.

(defun my-speedbar--reveal (orig &rest args)
  "Call ORIG; if the current file changed, scroll speedbar to show its row.
In the project view, first open the folders above the new file."
  (let ((before speedbar-last-selected-file)
        (file (buffer-file-name (window-buffer))))
    ;; Only on a change, so that a folder closed by hand stays closed.
    (when (and my-speedbar-project-view-p file (not (equal file before)))
      (with-current-buffer speedbar-buffer
        (let ((dir (file-name-as-directory (expand-file-name default-directory)))
              (file (expand-file-name file)))
          (when (string-prefix-p dir file)
            (dolist (part (butlast (split-string (substring file (length dir)) "/" t)))
              (setq dir (concat dir part "/"))
              (when (and (not (member dir speedbar-shown-directories))
                         (ignore-errors (speedbar-directory-line dir)))
                (speedbar-expand-line)))))))
    (prog1 (apply orig args)
      (when (and speedbar-last-selected-file
                 (not (equal before speedbar-last-selected-file))
                 (speedbar-window--live-p))
        (save-current-buffer
          (when (speedbar-find-selected-file speedbar-last-selected-file)
            (speedbar-position-cursor-on-line)
            (set-window-point speedbar--window (point))
            (unless (pos-visible-in-window-p (point) speedbar--window)
              (with-selected-window speedbar--window (recenter)))))))))

;; A redraw erases the buffer and restores the old scroll position, which no
;; longer matches the new contents.  Start from the top instead.  An in-place
;; expansion doesn't erase anything and keeps its position.
(defun my-speedbar--reset-top (orig &rest args)
  "Call ORIG with ARGS; if it redrew the speedbar buffer, scroll to the top."
  (if (not (buffer-live-p speedbar-buffer))
      (apply orig args)
    (let ((token (list nil)))
      ;; ORIG doesn't say whether it erased the buffer.  Stamp the first
      ;; character: if the stamp is gone afterwards, it did.
      (with-current-buffer speedbar-buffer
        (when (> (point-max) (point-min))
          (with-silent-modifications
            (put-text-property (point-min) (1+ (point-min))
                               'my-redraw-token token))))
      ;; ORIG leaves the speedbar buffer current, but the current-file update
      ;; later in the same timer tick reads `buffer-file-name' from here.
      (prog1 (save-current-buffer (apply orig args))
        (with-current-buffer speedbar-buffer
          (unless (eq (get-text-property (point-min) 'my-redraw-token) token)
            (goto-char (point-min))
            (when-let* ((win (get-buffer-window speedbar-buffer 0)))
              (set-window-point win (point-min))
              (set-window-start win (point-min)))))))))

;; Imenu returns just ("*Rescan*") when a file has no tags, which speedbar
;; treats as a real list.  Returning nil turns the file's button into [?].
(defun my-speedbar--no-tags (orig file)
  "Message \"No tags in FILE\" and return nil when ORIG finds no entries."
  (let ((result (funcall orig file)))
    (if (seq-every-p (lambda (e) (or (null e) (equal (car-safe e) "*Rescan*")))
                     (cdr result))
        (ignore (message "No tags in %s" (file-name-nondirectory file)))
      result)))

;;; Root header
;; Show the directory as clickable breadcrumbs in a fixed header line, like
;; Dirvish, in place of speedbar's root path line.

(defun my-speedbar--header ()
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

(defun my-speedbar--header-line (&rest _)
  "Show the header line in the files view only."
  (with-current-buffer speedbar-buffer
    (setq header-line-format
          (and (equal speedbar-initial-expansion-list-name "files")
               '(:eval (my-speedbar--header))))))

(defun my-speedbar--hide-root-line (orig &rest args)
  "Call ORIG with ARGS, then hide the root path line it drew."
  (let ((start (point)))
    (prog1 (apply orig args)
      (put-text-property start (point) 'invisible t))))

;;; Setup

(with-eval-after-load 'speedbar
  ;; The stock `dframe-help-echo' reads `dframe-help-echo-function' in whatever
  ;; buffer is current, so set it globally too, not only speedbar-locally.
  (setq-default dframe-help-echo-function #'my-speedbar-help-echo)
  (add-hook 'speedbar-mode-hook
            (lambda () (setq-local dframe-help-echo-function
                                   #'my-speedbar-help-echo)))
  (setq speedbar-show-unknown-files t
        ;; Follow the current file in terminal frames too; off there by default.
        speedbar-update-flag t
        speedbar-obj-do-check nil
        speedbar-vc-do-check nil
        speedbar-prefer-window t
        speedbar-window-side 'right
        speedbar--window-width 48
        speedbar-window-max-width 128)

  ;; `evil-collection' covers most keys, but not these.
  (map! :map speedbar-mode-map
        :n "q"  #'speedbar-close
        :n "ZQ" #'speedbar-close
        :n "p"  #'my-speedbar-project-view)

  (setq speedbar-easymenu-definition-special
        (append speedbar-easymenu-definition-special
                (list "----"
                      ["Copy Name" my-speedbar-copy-name
                       (save-excursion (beginning-of-line) (looking-at "[0-9]+: *[[<]"))]
                      ["Copy Full Path" my-speedbar-copy-path
                       (save-excursion (beginning-of-line) (looking-at "[0-9]+: *[[<]"))])))

  (advice-add 'speedbar-directory-buttons :around #'my-speedbar--hide-root-line)
  (advice-add 'speedbar-reconfigure-keymaps :after #'my-speedbar--header-line)

  (advice-add 'speedbar-window-mode :after #'my-speedbar-window-open)
  (advice-add 'speedbar-item-info-file-helper :around #'my-speedbar-item-info-vc)
  (advice-add 'speedbar-insert-image-button-maybe :around #'my-speedbar-glyph)
  (advice-add 'speedbar-file-lists :around #'my-speedbar-project-file-lists)
  (advice-add 'speedbar-update-directory-contents :around
              #'my-speedbar-project-update-contents)
  (advice-add 'speedbar-update-directory-contents :after #'my-speedbar--colorize)
  (advice-add 'speedbar-update-directory-contents :around #'my-speedbar--reset-top)
  (advice-add 'speedbar-update-localized-contents :around
              #'my-speedbar-project-update-localized)
  (advice-add 'speedbar-change-initial-expansion-list :before
              #'my-speedbar-project-view-exit)
  (advice-add 'speedbar-change-initial-expansion-list :after
              #'my-speedbar--files-view-shown)
  (advice-add 'speedbar-refresh :before #'my-speedbar-project-refresh)
  (advice-add 'speedbar-update-current-file :around #'my-speedbar--reveal)
  (advice-add 'speedbar-update-current-file :after #'my-speedbar--colorize)
  (advice-add 'speedbar-expand-line :after #'my-speedbar--colorize)
  (add-hook 'after-save-hook #'my-speedbar--colorize-after-save)
  (advice-add 'speedbar-fetch-dynamic-tags :around #'my-speedbar--no-tags)
  ;; Follow the current file sooner than `dframe-update-speed', which other
  ;; dframe users share.
  (advice-add 'speedbar-set-timer :filter-args
              (lambda (args) (if (car args) '(0.2) args)))

  ;; Without this, Markdown files can't be expanded into tags.
  (speedbar-add-supported-extension '(".md" ".markdown")))

;; Name the project in the mode line while in the project view.
(with-eval-after-load 'doom-modeline
  (doom-modeline-def-segment speedbar-name
    (if (not my-speedbar-project-view-p)
        (propertize " %b" 'face (doom-modeline-face 'doom-modeline-buffer-major-mode))
      (concat
       (propertize " project: " 'face (doom-modeline-face 'doom-modeline-buffer-major-mode))
       (propertize (string-replace
                    "%" "%%" (file-name-nondirectory
                              (directory-file-name my-speedbar--project-root)))
                   'face (doom-modeline-face 'doom-modeline-project-name)))))

  (doom-modeline-def-segment speedbar-info
    (concat
     (propertize "%l " 'face (doom-modeline-face))
     (unless my-speedbar-project-view-p
       (propertize (doom-modeline-project-name)
                   'face (doom-modeline-face 'doom-modeline-project-name))))))

;;; speedbar-config.el ends here
