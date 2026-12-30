;;; $DOOMDIR/+ai.el --- Copilot, gptel, ECA and agents -*- lexical-binding: t; -*-

;;; Agent shell

;; WSL's logind denies sleep inhibitors, and Windows manages sleep anyway.
(when my/wsl-p
  (setq agent-shell-inhibit-system-sleep nil))

(after! agent-shell
  (setq agent-shell-preferred-agent-config 'claude-opus-5.6))

;;; Copilot

(use-package! copilot
  :commands (copilot-mode copilot-complete)
  :init
  (defun my/copilot-eligible-p ()
    (and (not buffer-read-only)
         buffer-file-name
         (not (file-remote-p buffer-file-name))
         (< (buffer-size) 200000)))
  (defun my/copilot-arm-on-edit-h ()
    "Activate copilot the first time the buffer is modified."
    (when (and (derived-mode-p 'prog-mode) (my/copilot-eligible-p))
      (add-hook 'first-change-hook (lambda () (copilot-mode 1)) nil t)))
  (add-hook! 'doom-first-input-hook
    (add-hook 'prog-mode-hook #'my/copilot-arm-on-edit-h))
  ;; Starting the server takes ~1s; do it while idle, not on the first edit.
  (add-hook! 'doom-first-file-hook
    (defun my/copilot-prestart-h ()
      (run-with-idle-timer
       2 nil (lambda ()
               (with-demoted-errors "Copilot prestart: %S"
                 (require 'copilot)
                 (unless (copilot--connection-alivep)
                   (copilot--start-server)))))))
  :config
  (map! :map copilot-completion-map
        "<tab>"   #'copilot-accept-completion
        "TAB"     #'copilot-accept-completion
        "C-TAB"   #'copilot-accept-completion-by-word
        "C-<tab>" #'copilot-accept-completion-by-word
        "C-n"     #'copilot-next-completion
        "C-p"     #'copilot-previous-completion)
  (setq copilot-indentation-alist
        (append '((nix-ts-mode 2) (emacs-lisp-mode 2) (lisp-interaction-mode 2)
                  (text-mode 2) (org-mode 2) (markdown-mode 2)
                  (gfm-mode 2) (default 2))
                copilot-indentation-alist)
        copilot-max-char 1000000)
  (when my/work-host-p
    (setopt copilot-lsp-settings '(:github-enterprise (:uri "https://siemens.ghe.com")))))

;;; gptel

;; The work host sets its own backend in work.el.
(unless my/work-host-p
  (use-package! gptel
    :defer t
    :hook (gptel-post-stream-hook . gptel-auto-scroll)
    :config
    (setq gptel-include-reasoning 'ignore
          gptel-model 'gpt-4.1
          gptel-backend (gptel-make-gh-copilot "Copilot"))
    ;; Heavy backends are only registered the first time the menu is opened.
    (add-transient-hook! 'gptel-menu
      (gptel-make-gemini "Gemini" :key #'gptel-api-key-from-auth-source :stream t)
      (gptel-make-kagi   "Kagi"   :key #'gptel-api-key-from-auth-source)
      (gptel-make-openai "Groq"
        :host "api.groq.com" :endpoint "/openai/v1/chat/completions"
        :stream t :key #'gptel-api-key-from-auth-source
        :models '(openai/gpt-oss-120b openai/gpt-oss-20b qwen/qwen3.8-27b))
      (gptel-make-openai "MistralLeChat"
        :host "api.mistral.ai" :endpoint "/v1/chat/completions"
        :protocol "https" :key #'gptel-api-key-from-auth-source
        :models '("mistral-small"))
      (gptel-make-openai "Github Models"
        :host "models.inference.ai.azure.com" :endpoint "/chat/completions?api-version=2024-05-01-preview"
        :stream t :key #'gptel-api-key-from-auth-source
        :models '(gpt-4o))
      (gptel-make-openai "NovitaAI"
        :host "api.novita.ai" :endpoint "/v3/openai"
        :key #'gptel-api-key-from-auth-source :stream t
        :models '(;; has many more, check https://novita.ai/llm-api
                  meta-llama/llama-3.2-1b-instruct
                  qwen/qwen3-4b-fp8
                  baidu/ernie-4.5-0.3b
                  google/gemma-3-1b-it))
      (gptel-make-openai "AI/ML API"
        :host "api.aimlapi.com" :endpoint "/v1/chat/completions"
        :stream t :key #'gptel-api-key-from-auth-source
        :models '(google/gemma-3n-e4b-it
                  google/gemma-3-12b-it
                  google/gemma-3-4b-it
                  google/gemma-3-1b-it
                  gpt-4o))
      (gptel-make-openai "OpenRouter"
        :host "openrouter.ai" :endpoint "/api/v1/chat/completions"
        :stream t :key #'gptel-api-key-from-auth-source
        :models '(z-ai/glm-5.3:free
                  nvidia/nemotron-3-ultra-550b-a55b:free
                  nvidia/nemotron-3.5-super-vl:free
                  nvidia/nemotron-3.5-lightning:free
                  nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free
                  google/gemma-4-31b-it:free
                  google/gemma-4-26b-a4b-it:free
                  prime-intellect/intellect-4:free
                  recursive/flint-v1.1:free
                  liquid/lfm-3-1.7b:free))
      (when (fboundp 'macher-install)
        (run-with-idle-timer 1 nil #'macher-install)))))

(after! gptel
  (setopt gptel-default-mode #'org-mode
          gptel-prompt-prefix-alist '((markdown-mode . "# ") (org-mode . "* ") (text-mode . "# "))
          gptel-response-prefix-alist '((markdown-mode . "## \ueb08\n") (org-mode . "** \ueb08\n") (text-mode . "## \ueb08\n")))

  (gptel-make-preset 'agent-context
    :description "Add project-specific AGENTS.md to context."
    :context
    '(:function
      (lambda (context)
        (let ((file (seq-some
                     (lambda (name)
                       (when-let* ((dir (locate-dominating-file "." name)))
                         (expand-file-name name dir)))
                     '("AGENTS.md" "CLAUDE.md"))))
          (if (and file (not (member file context)))
              (cons file context)
            context))))))

(use-package! gptel-agent
  :defer t
  :init
  (after! gptel
    (add-transient-hook! 'gptel-menu
      (require 'gptel-agent)
      (gptel-agent-update))))

(map! "<f1>" #'gptel-quick)

(after! macher
  (setopt macher-action-buffer-ui 'org)
  (add-to-list 'display-buffer-alist
               '("\\*macher-patch:.*\\*"
                 (display-buffer-in-side-window)
                 (side . right))))

;;; ECA

(defvar my/eca-archive-dir "~/Documents/org/eca/"
  "Directory where ECA chats are archived as Markdown.")

(defvar-local my/eca-archive-file nil
  "File the current chat is archived to.")

(defun my/eca-archive-chat-h ()
  "Write the current chat to `my/eca-archive-dir'."
  (when (derived-mode-p 'eca-chat-mode)
    (with-demoted-errors "ECA archive: %S"
      (unless my/eca-archive-file
        (let ((title (replace-regexp-in-string
                      "[^[:alnum:]]+" "-"
                      (or eca-chat--custom-title eca-chat--title "chat")))
              (id (format "%s" eca-chat--id)))
          (setq my/eca-archive-file
                (expand-file-name
                 (format "%s-%s-%s.md"
                         (format-time-string "%Y%m%dT%H%M%S")
                         (truncate-string-to-width title 60)
                         (substring id 0 (min 8 (length id))))
                 my/eca-archive-dir))))
      (make-directory (file-name-directory my/eca-archive-file) t)
      (let ((coding-system-for-write 'utf-8))
        (save-restriction
          (widen)
          (write-region (point-min) (point-max) my/eca-archive-file nil 'silent))))))

(defun my/eca-toggle-workspaces ()
  "Show or hide the ECA workspaces dashboard."
  (interactive)
  (if-let* ((window (get-buffer-window "*eca-workspaces*")))
      (quit-window nil window)
    (eca-workspaces)))

(after! eca
  (setopt eca-chat-use-side-window nil
          eca-chat-custom-behavior nil
          eca-chat-parent-mode 'markdown-mode
          eca-api-response-timeout 15)

  ;; Save a readable copy of each chat after every finished turn.
  (add-hook 'eca-chat-finished-hook #'my/eca-archive-chat-h)

  ;; Start a new file after a clear, so the earlier archive isn't overwritten.
  (defadvice! my/eca-archive-new-file-after-clear-a (&rest _)
    :after #'eca-chat--clear
    (setq my/eca-archive-file nil))

  ;; Let later capfs (cape-file, etc.) run when eca has no candidates.
  (defadvice! my/eca-chat-capf-non-exclusive-a (result)
    :filter-return #'eca-chat-completion-at-point
    (when result (append result '(:exclusive no))))

  (map! :map (markdown-mode-map evil-markdown-mode-map)
        "TAB" nil
        :n "<tab>" nil))

(add-hook! 'eca-chat-mode-hook
  (defun my/eca-chat-setup-h ()
    (remove-hook 'completion-at-point-functions #'yasnippet-capf t)
    (markdown-toggle-markup-hiding -1)))

(after! eca-chat
  (map! :map eca-chat-mode-map
        "<return>" nil
        "RET" nil
        :i "<return>" nil
        :i "RET" nil
        :n "<return>" #'eca-chat--key-pressed-return
        :n "RET" #'eca-chat--key-pressed-return
        :i "s-<return>" #'eca-chat--key-pressed-return
        "C-c C-y" #'eca-chat-tool-call-accept-all
        "C-c !" #'eca-chat-tool-call-accept-all-and-remember
        "C-c C-g" #'eca-chat-stop-prompt
        :i "M-RET" #'eca-chat--key-pressed-return
        :i "M-p" #'eca-chat--key-pressed-previous-prompt-history
        :i "M-n" #'eca-chat--key-pressed-next-prompt-history
        :n "M-p" #'eca-chat-go-to-prev-expandable-block
        :n "M-n" #'eca-chat-go-to-next-expandable-block
        :n "<tab>" #'eca-chat-toggle-expandable-block
        :n "TAB" #'eca-chat-toggle-expandable-block
        :n ",," #'eca-transient-menu
        (:localleader
         "n" #'tab-line-switch-to-next-tab
         "p" #'tab-line-switch-to-prev-tab
         "b" #'eca-chat-cycle-agent
         "t" #'eca-chat-toggle-trust
         "f" #'eca-chat-fork
         (:prefix ("w" . "workspace")
                  "a" #'eca-chat-add-workspace-root
                  "r" #'eca-chat-remove-workspace-root
                  "w" #'my/eca-toggle-workspaces))))

(after! eca-workspaces
  (map! :map eca-workspaces-mode-map
        :localleader
        "w w" #'my/eca-toggle-workspaces))
