import { useEffect, useState } from "react"
import { Toaster as Sonner, toast } from "sonner"

const Toaster = ({
  ...props
}) => {
  // ikut tema aplikasi (class "dark" di <html>), bukan tema sistem operasi
  const isDark = () => typeof document !== "undefined" && document.documentElement.classList.contains("dark")
  const [theme, setTheme] = useState(isDark() ? "dark" : "light")
  useEffect(() => {
    const obs = new MutationObserver(() => setTheme(isDark() ? "dark" : "light"))
    obs.observe(document.documentElement, { attributes: true, attributeFilter: ["class"] })
    return () => obs.disconnect()
  }, [])

  return (
    <Sonner
      theme={theme}
      className="toaster group"
      toastOptions={{
        classNames: {
          toast:
            "group toast group-[.toaster]:bg-background group-[.toaster]:text-foreground group-[.toaster]:border-border group-[.toaster]:shadow-lg",
          description: "group-[.toast]:text-muted-foreground",
          actionButton:
            "group-[.toast]:bg-primary group-[.toast]:text-primary-foreground",
          cancelButton:
            "group-[.toast]:bg-muted group-[.toast]:text-muted-foreground",
        },
      }}
      {...props} />
  );
}

export { Toaster, toast }
