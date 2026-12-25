;;; work.el --- Host-specific configuration for work development machine -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2022 Ahmet Cemal Özgezer
;;
;; Author: Ahmet Cemal Özgezer <ozgezer@gmail.com>
;; Maintainer: Ahmet Cemal Özgezer <ozgezer@gmail.com>
;; Created: December 13, 2022
;; Modified: December 13, 2022
;; Version: 1.0.0
;; Keywords: development projectile magit compression
;; Homepage: https://github.com/acml/nix-config
;; Package-Requires: ((emacs "31.1") (projectile "2.0") (magit "3.0") (gptel "0.9.9.6"))
;;
;; This file is not part of GNU Emacs.
;;
;;; Commentary:
;;
;; Host-specific configuration for the work development machine.
;; This module provides:
;; - Custom project type definitions for CM12425, CM12435, and CP12431 projects
;; - Enhanced Magit repository discovery for multi-repo projects
;; - File type associations and compression handling
;; - GPT integration for development assistance
;;
;;; Code:

(eval-when-compile
  (require 'cl-lib)
  (require 'xml))

;;; Configuration Constants

(defconst work-project-config-file "proj.default.ini"
  "Name of the project configuration file.")

(defconst work-makefile-extensions '("\\.igt\\'" "/GNUoptionsfile\\'")
  "File patterns that should use 'makefile-gmake-mode'.")

(defconst work-lzma-excluded-files '("Makefile.lzma")
  "Files that should not be decompressed as LZMA.")

;;; Utility Functions

(defvar work--ini-cache (make-hash-table :test 'equal)
  "Cache of parsed INI files, keyed by (file . mtime).")

(defun work--parse-ini-file (file-path)
  "Parse INI file at FILE-PATH and return an alist of key-value pairs.
Cached by file modification time."
  (when-let* ((attrs     (file-attributes file-path))
              (mtime     (float-time (file-attribute-modification-time attrs)))
              (cache-key (cons file-path mtime)))
    (or (gethash cache-key work--ini-cache)
        (condition-case err
            (with-work-buffer
              (insert-file-contents file-path)
              (let (parsed)
                (goto-char (point-min))
                (while (re-search-forward
                        "^\\s-*\\([^#;\n=]+\\)\\s-*=\\([^\n]*\\)$"
                        nil t)
                  (let ((key   (string-trim (match-string 1)))
                        (value (string-trim (match-string 2))))
                    (unless (string-empty-p key)
                      (push (cons (intern key) value) parsed))))
                (my/cache-cap! work--ini-cache 128)
                (puthash cache-key parsed work--ini-cache)
                parsed))
          (error
           (message "Error parsing INI file %s: %s"
                    file-path (error-message-string err))
           nil)))))

(defun work--get-project-main-folder (project-root)
  "Get the main folder path from project configuration in PROJECT-ROOT.
Returns nil if configuration is not found or invalid."
  (when-let* ((config-file (expand-file-name work-project-config-file project-root))
              (parsed-values (work--parse-ini-file config-file))
              (main-folder (cdr (assoc 'mainFolders parsed-values))))
    (string-trim main-folder "\"" "\"")))

(defun work--get-project-config-path (project-root)
  "Get the project configuration XML file path from PROJECT-ROOT.
Returns nil if configuration is not found."
  (when-let* ((config-file (expand-file-name work-project-config-file project-root))
              (parsed (work--parse-ini-file config-file))
              (project-config (cdr (assoc 'projectConfig parsed)))
              (main-folder (string-trim (or (cdr (assoc 'mainFolders parsed)) "") "\"" "\"")))
    (expand-file-name project-config (expand-file-name main-folder project-root))))

;;; Magit Integration

(defvar-local work--magit-repo-dirs nil
  "Repository directories computed for this repolist buffer.")

(defvar work--magit-repo-cache (make-hash-table :test 'equal)
  "Cache of magit repository directory lists, keyed by (project-root . xml-mtime).")

(defun work--collect-magit-repositories (project-root main-folder xml-file)
  "Collect repository directories from PROJECT-ROOT, MAIN-FOLDER, and XML-FILE.
Returns a list of directory paths suitable for `magit-repository-directories`."
  (let ((repositories '()))
    ;; Add main folder
    (push (cons (expand-file-name main-folder project-root) 0) repositories)

    ;; Parse XML and add component folders
    (when (and xml-file (file-readable-p xml-file))
      (condition-case err
          (let ((parsed-xml (xml-parse-file xml-file)))
            (dolist (node (xml-get-children (car parsed-xml) 'component))
              (when-let ((folder (xml-get-attribute-or-nil node 'folder)))
                (push (cons (expand-file-name (string-remove-prefix "/" folder) project-root) 0)
                      repositories))))
        (error
         (message "Error parsing XML file %s: %s" xml-file (error-message-string err)))))

    repositories))

(defun work--magit-project-repo-dirs ()
  "Compute repo dirs for the current project, or nil."
  (when-let* ((project-root (projectile-project-root))
              (main-folder  (work--get-project-main-folder project-root))
              (xml-file     (work--get-project-config-path project-root))
              (key (cons project-root
                         (float-time
                          (file-attribute-modification-time
                           (file-attributes xml-file))))))
    (or (gethash key work--magit-repo-cache)
        (progn
          (my/cache-cap! work--magit-repo-cache 32)
          (puthash key
                   (work--collect-magit-repositories
                    project-root main-folder xml-file)
                   work--magit-repo-cache)))))

(defadvice! work--enhance-magit-repositories (fn &rest args)
  "Use project-specific repository directories when available."
  :around #'magit-repolist-setup
  (let* ((dirs (or (work--magit-project-repo-dirs)
                   ;; re-invoked from inside the repolist buffer
                   (and (derived-mode-p 'magit-repolist-mode)
                        work--magit-repo-dirs)))
         (magit-repository-directories (or dirs magit-repository-directories))
         (buf (apply fn args)))
    (when dirs
      (when-let ((b (or buf (get-buffer "*Magit Repositories*"))))
        (with-current-buffer b (setq work--magit-repo-dirs dirs))))
    buf))

(defadvice! work--enhance-magit-repolist-refresh (fn &rest args)
  "Keep project-specific repo dirs on refresh (`g')."
  :around #'magit-repolist-refresh
  (let ((magit-repository-directories
         (or work--magit-repo-dirs magit-repository-directories)))
    (apply fn args)))

;;; Dired VC Status

;; The root of a git_dt project, and folders such as cp1200/components, are not
;; repositories themselves, so diff-hl has nothing to show there.  Summarize the
;; status of the repositories below them instead.
(after! diff-hl-dired
  (defconst work--repo-status-script
    "xargs -0 -r -P8 -n1 sh -c 's=$(git -C \"$0\" status --porcelain 2>/dev/null | cut -c1-2 | sort -u | tr \"\\n\" ,); printf \"%s\\t%s\\n\" \"$s\" \"$0\"'"
    "Print the distinct status codes of each NUL-separated repository on stdin.")

  (defvar-local work--dired-repo-processes nil
    "Alist of (DIR . PROCESS) for the status sweeps of this Dired buffer.")

  (defun work--repos-below (dir)
    "Return the project's repositories below DIR, relative to it."
    (let ((default-directory dir))
      (when (locate-dominating-file dir work-project-config-file)
        (delete-dups
         (append
          (cl-loop for (repo . _) in (work--magit-project-repo-dirs)
                   when (and (string-prefix-p dir repo) (file-directory-p repo))
                   collect (directory-file-name (file-relative-name repo dir)))
          ;; Clones that the project configuration does not mention.
          (cl-loop for name in (file-name-all-completions "" dir)
                   when (and (directory-name-p name)
                             (not (member name '("./" "../")))
                             (file-exists-p (expand-file-name ".git" name)))
                   collect (directory-file-name name)))))))

  (defun work--repo-status-entries (output)
    "Convert the OUTPUT of `work--repo-status-script' to VC (FILE STATE) entries."
    (cl-loop for line in (split-string output "\n" t)
             for (codes repo) = (split-string line "\t")
             nconc (cl-loop for code in (split-string codes "," t)
                            collect (list (concat repo "/")
                                          (pcase code
                                            ("??" 'unregistered)
                                            ("A " 'added)
                                            ("D " 'removed)
                                            (_ 'edited))))))

  (defun work--dired-update-repos (dir callback)
    "Summarize the repositories below DIR, unless DIR is under version control.
CALLBACK receives a (FILE . TYPE) alist, in the current buffer."
    (when-let* (((not (file-remote-p dir)))
                (dir (file-name-as-directory (expand-file-name dir)))
                ((not (ignore-errors (vc-responsible-backend dir))))
                (repos (work--repos-below dir)))
      (let* ((buffer (current-buffer))
             (default-directory dir)
             (process-environment (cons "GIT_OPTIONAL_LOCKS=0" process-environment))
             (process
              (make-process
               :name "dired-repo-status"
               :buffer (generate-new-buffer " *dired-repo-status*")
               :command (list "sh" "-c" work--repo-status-script)
               :connection-type 'pipe
               :noquery t
               :sentinel
               (lambda (process _event)
                 (unless (process-live-p process)
                   (let ((entries (with-current-buffer (process-buffer process)
                                    (work--repo-status-entries
                                     (buffer-substring-no-properties
                                      (point-min) (point-max))))))
                     (kill-buffer (process-buffer process))
                     (when (and (buffer-live-p buffer)
                                (eq (process-status process) 'exit))
                       (with-current-buffer buffer
                         (funcall callback
                                  (my/diff-hl-dired--child-types dir entries))))))))))
        ;; A sweep can take seconds on a cold disk cache; keep only the latest.
        (when-let* ((old (alist-get dir work--dired-repo-processes nil nil #'equal))
                    ((process-live-p old)))
          (kill-process old))
        (setf (alist-get dir work--dired-repo-processes nil nil #'equal) process)
        (process-send-string process (mapconcat #'identity repos "\0"))
        (process-send-eof process))))

  (defadvice! work--dired-update-root-a (&rest _)
    "Show the status of the repositories below the listed directory."
    :after #'diff-hl-dired-update
    (work--dired-update-repos default-directory #'diff-hl-dired-highlight-items))

  (defadvice! work--dired-update-subtree-a (dir)
    "Show the status of the repositories below the expanded subtree DIR."
    :after #'my/diff-hl-dired-update-subtree
    (when (bound-and-true-p diff-hl-dired-mode)
      (work--dired-update-repos
       dir (lambda (types) (my/diff-hl-dired--show-subtree dir types))))))

;;; Multi-Magit Integration

(after! multi-magit
  (defun work--multi-magit-repo-dirs ()
    "Project repo dirs, falling back to the buffer-local ones."
    (or (work--magit-project-repo-dirs)
        (and (derived-mode-p 'multi-magit-repolist-mode
                             'multi-magit-branchlist-mode)
             work--magit-repo-dirs)))

  (defadvice! work--project-multi-magit-repositories (fn)
    "Return the current project's repositories, if it configures any."
    :around #'my/multi-magit-repositories
    (let ((magit-repository-directories
           (or (work--multi-magit-repo-dirs) magit-repository-directories)))
      (funcall fn)))

  (defadvice! work--enhance-multi-magit-repositories (fn &rest args)
    "Use project-specific repository directories in multi-magit repolist."
    :around #'multi-magit-list-repositories
    (let* ((dirs (work--multi-magit-repo-dirs))
           (magit-repository-directories (or dirs magit-repository-directories))
           (res (apply fn args)))
      (when dirs
        (when-let ((b (get-buffer "*Multi-Magit Repositories*")))
          (with-current-buffer b (setq work--magit-repo-dirs dirs))))
      res))

  (defadvice! work--enhance-multi-magit-branches (fn &rest args)
    "Use project-specific repository directories in multi-magit branchlist."
    :around #'multi-magit-list-branches
    (let* ((dirs (work--multi-magit-repo-dirs))
           (magit-repository-directories (or dirs magit-repository-directories))
           (res (apply fn args)))
      (when dirs
        (when-let ((b (get-buffer "*Multi-Magit Branches*")))
          (with-current-buffer b (setq work--magit-repo-dirs dirs))))
      res)))

;;; Projectile Integration

(defun work--project-has-files-p (required-files excluded-files &optional dir)
  "Check if project has REQUIRED-FILES but not EXCLUDED-FILES in DIR.
DIR defaults to current project root."
  (and (projectile-verify-files required-files dir)
       (not (cl-some (lambda (f) (projectile-verify-file f dir)) excluded-files))))

(after! projectile
  (add-to-list 'projectile-project-root-files-bottom-up "cp1200")
  ;; CM12425 Project Type
  (defun work--cm12425-project-p (&optional dir)
    "Check if DIR contains a CM12425 project."
    (work--project-has-files-p '("le_nbg2") '("proj.default.ini" "tools") dir))

  (projectile-register-project-type 'cm12425 #'work--cm12425-project-p
                                    :project-file "cp1200"
                                    :compilation-dir "cp1200/cp1242-5/make"
                                    :compile "build_cp_1242-5.bat")

  ;; CM12435 Project Type
  (defun work--cm12435-project-p (&optional dir)
    "Check if DIR contains a CM12435 project."
    (work--project-has-files-p '("audis_tools" "le_nbg" "le_nbg2" "tools")
                               '("proj.default.ini" "cp1500")
                               dir))

  (projectile-register-project-type 'cm12435 #'work--cm12435-project-p
                                    :project-file "cp1200"
                                    :compilation-dir "cp1200/cp1243-5/csd"
                                    :compile "set -o pipefail && mkdir -p log && unbuffer make -j $(( $(nproc)*2 )) -l $(nproc --ignore=1) -s |& tee log/build-$(date -Iseconds).log")

  ;; CP12431 Project Type
  (defun work--cp12431-project-p (&optional dir)
    "Check if DIR contains a CP12431 project."
    (work--project-has-files-p '("audis_linux" "audis_tools" "audis_utils" "cp1500" "le_nbg2")
                               '("proj.default.ini")
                               dir))

  (projectile-register-project-type 'cp12431 #'work--cp12431-project-p
                                    :project-file "cp1200"
                                    :compilation-dir "cp1200/cp1243-1/csd"
                                    :compile "set -o pipefail && mkdir -p log && unbuffer make -j $(( $(nproc)*2 )) -l $(nproc --ignore=1) -s |& tee log/build-$(date -Iseconds).log")

  ;; Git DT Project Type
  (defun work--git-dt-compilation-dir ()
    "Get compilation directory for git_dt projects."
    (when-let* ((project-root (projectile-project-root))
                (main-folder (work--get-project-main-folder project-root)))
      (format "%s/csd" main-folder)))

  (projectile-register-project-type 'git_dt (list work-project-config-file)
                                    :project-file work-project-config-file
                                    :compilation-dir #'work--git-dt-compilation-dir
                                    :compile "set -o pipefail && mkdir -p log && unbuffer ./docker_make.sh -j $(( $(nproc)*2 )) -l $(nproc --ignore=1) -s |& tee log/build-$(date -Iseconds).log"
                                    :configure "git dt checkout -f"))

;;; File Type Associations
(add-to-list 'auto-mode-alist '("\\.fct\\'" . c-mode))
(setq auto-mode-alist
      (nconc (mapcar (lambda (ext) (cons ext 'makefile-gmake-mode))
                     work-makefile-extensions)
             auto-mode-alist))

;;; Compression Handling

;; jka-compr advice: the cheap `member` becomes O(1) and avoids `file-name-nondirectory'
(defconst work-lzma-excluded-set
  (let ((h (make-hash-table :test 'equal)))
    (dolist (f work-lzma-excluded-files) (puthash f t h))
    h))

(defadvice! work--jka-compr-skip-excluded (fn filename)
  :around #'jka-compr-get-compression-info
  (unless (and filename
               (gethash (file-name-nondirectory filename) work-lzma-excluded-set))
    (funcall fn filename)))

;;; Search Integration

(after! consult
  (defvar work--ripgrep-extra
    " --pre-glob 'Makefile.lzma' --pre 'cat'")
  (defadvice! work--enhance-consult-ripgrep (fn &rest args)
    :around #'consult--ripgrep-make-builder
    (let ((consult-ripgrep-args
           (concat consult-ripgrep-args work--ripgrep-extra)))
      (apply fn args))))

;;; GPT Integration

;; gptel hardcodes github.com for Copilot auth (karthink/gptel#1580); send it
;; to the enterprise instead.
(defun my/gptel-ghe-url-a (args)
  (cons (thread-last (car args)
                     (string-replace "https://github.com/login/"
                                     "https://siemens.ghe.com/login/")
                     (string-replace "https://api.github.com/copilot_internal/"
                                     "https://api.siemens.ghe.com/copilot_internal/"))
        (cdr args)))

(after! gptel
  (advice-add 'gptel--url-retrieve :filter-args #'my/gptel-ghe-url-a)
  ;; Keep github.com tokens apart from the enterprise ones.
  (setq gptel-gh-github-token-file (concat doom-cache-dir "copilot-chat/ghe-github-token")
        gptel-gh-token-file (concat doom-cache-dir "copilot-chat/ghe-token"))
  (setf (alist-get "ChatGPT" gptel--known-backends nil 'remove #'equal) nil)
  (setq gptel-model   'claude-opus-5.6
        gptel-backend (gptel-make-gh-copilot "Copilot Enterprise" :host "copilot-api.siemens.ghe.com"))
  (add-transient-hook! 'gptel-menu
    (when (fboundp 'macher-install) (macher-install))))

(after! dirvish
  (add-to-list 'dirvish-quick-access-entries
               '("c" "/smb:z004cvhz%ad001.siemens.net@tristkfilesrv:/Data/008_Projects/CP1200/" "CP1200")
               'append))

(provide 'work)
;;; work.el ends here
